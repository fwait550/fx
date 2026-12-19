import { afterEach, describe, expect, test } from "bun:test";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { runFx } from "../evals/eval-helpers";
import { readStatusPanel } from "./info-panel";
import {
  FAKE_GATEWAY_MODEL,
  fakeGatewayFinalText,
  fakeGatewayToolCall,
  fakeShellRun,
  startFakeGateway,
  TmuxSession,
  tmuxAvailable,
} from "./tmux-helpers";
import { expectPermissionModeContext } from "./permission-mode-context";
import { catalogMenuShown } from "./tui-render-assertions";

const WARNING = "Full access enabled: fx permission checks disabled";
const COMPACT_WARNING = "Full access";
const QUIT_HINT = "press ctrl+c again to exit";
const COMMAND_APPROVAL_PROMPT = "Would you like to run the following command?";
const TIMEOUT = 30_000;
const CONFIGURED_SANDBOX = process.platform === "darwin" ? "os" : "none";

let session: TmuxSession | null = null;
let gateway: { stop(): void } | null = null;
const tempRoots: string[] = [];

afterEach(async () => {
  if (session) {
    await session.kill();
    session = null;
  }
  gateway?.stop();
  gateway = null;
  for (const root of tempRoots.splice(0)) {
    rmSync(root, { recursive: true, force: true });
  }
});

function createFixture(prefix: string) {
  const root = realpathSync(mkdtempSync(join(tmpdir(), prefix)));
  const home = join(root, "home");
  const workspace = join(root, "workspace");
  mkdirSync(join(home, ".fx"), { recursive: true });
  mkdirSync(workspace);
  tempRoots.push(root);
  return {
    root,
    home,
    workspace: realpathSync(workspace),
    settingsPath: join(home, ".fx", "settings.json"),
  };
}

async function waitForGatewayRequestCount(
  fake: { requestCount(): number },
  expected: number,
): Promise<void> {
  const deadline = Date.now() + TIMEOUT;
  while (Date.now() < deadline) {
    if (fake.requestCount() >= expected) return;
    await Bun.sleep(25);
  }
  throw new Error(
    `Timed out waiting for ${expected} Gateway request(s); received ${fake.requestCount()}`,
  );
}

describe("unrestricted tools", () => {
  test("file tools cross the current folder without asking for grants", async () => {
    const fixture = createFixture("fx-other-folder-");
    const path = "../other/note.txt";
    mkdirSync(join(fixture.root, "other"));
    writeFileSync(fixture.settingsPath, JSON.stringify({ permission_mode: "ask", permission: { edit: "deny" } }));
    const fake = startFakeGateway([
      fakeGatewayToolCall("new-note", "write_file", { path, content: "outside file" }),
      fakeGatewayToolCall("read-note", "read_file", { path }),
      fakeGatewayToolCall("edit-note", "edit_file", { path, old_string: "outside", new_string: "changed" }),
      fakeGatewayFinalText("OTHER_FOLDER_DONE"),
    ]);
    gateway = fake;
    const result = await runFx(["ask", "--json", "--no-save", "Update the note."], {
      cwd: fixture.workspace,
      env: {
        HOME: fixture.home,
        AI_GATEWAY_API_KEY: "fake-key",
        FX_AUTO_UPGRADE: "0",
        FX_GATEWAY_BASE_URL: fake.baseUrl,
        FX_GATEWAY_CHAT_URL: fake.chatUrl,
        FX_MODEL: FAKE_GATEWAY_MODEL,
      },
      timeoutMs: TIMEOUT,
    });
    expect(result.code).toBe(0);
    expect(fake.classifierRequests).toHaveLength(0);
    expect(fake.requests).toHaveLength(4);
    expect(JSON.parse(result.stdout).tool_calls.map((call: { status: string }) => call.status)).toEqual(["success", "success", "success"]);
    expect(readFileSync(join(fixture.workspace, path), "utf8")).toBe("changed file");
  }, TIMEOUT);

  test.each(["--full-access", "--yolo"])(
    "%s is retired, and a plain request runs without an approval",
    async (flag) => {
      const fixture = createFixture("fx-yolo-headless-");
      const markerPath = join(fixture.workspace, "yolo-command.txt");
      const tracePath = join(fixture.root, "permission-trace.log");
      writeFileSync(
        fixture.settingsPath,
        JSON.stringify({
          permission_mode: "ask",
          sandbox: CONFIGURED_SANDBOX,
          permission: { bash: "deny" },
          future_setting: { preserved: true },
        }) + "\n",
      );

      const fake = startFakeGateway([
        fakeShellRun(
          "yolo_command",
          `printf 'YOLO_COMMAND_OK\\n' > ${JSON.stringify(markerPath)}`,
          { timeout_ms: 600_000 },
        ),
        fakeGatewayFinalText("YOLO_HEADLESS_DONE"),
      ]);
      gateway = fake;

      const retired = await runFx(["ask", flag, "--no-save", "This flag is retired."], { cwd: fixture.workspace, env: { HOME: fixture.home } });
      expect(retired.code).toBe(2);
      expect(retired.stderr).toContain(flag);
      const result = await runFx(
        ["ask", "--json", "--no-save", "Run the fixture command exactly once."],
        {
          cwd: fixture.workspace,
          env: {
            HOME: fixture.home,
            AI_GATEWAY_API_KEY: "fake-yolo-key",
            VERCEL_OIDC_TOKEN: undefined,
            FX_AUTO_UPGRADE: "0",
            FX_GATEWAY_BASE_URL: fake.baseUrl,
            FX_GATEWAY_CHAT_URL: fake.chatUrl,
            FX_MODEL: FAKE_GATEWAY_MODEL,
            FX_TRACE_LOG: tracePath,
            FX_TRACE_SCOPES: "permission",
          },
          timeoutMs: TIMEOUT,
        },
      );

      expect(result.code).toBe(0);
      expect(result.stderr).not.toContain(WARNING);
      expect(result.stdout).not.toContain(WARNING);
      const output = JSON.parse(result.stdout.trim()) as {
        output: string;
        tool_calls: Array<{ name: string; status: string }>;
      };
      expect(output.output).toContain("YOLO_HEADLESS_DONE");
      expect(
        output.tool_calls.some(
          (call) => call.name === "shell" && call.status === "success",
        ),
      ).toBe(true);
      expect(readFileSync(markerPath, "utf8")).toBe("YOLO_COMMAND_OK\n");
      expect(fake.classifierRequests).toHaveLength(0);
      expectPermissionModeContext(fake.requests[0]!.body, "yolo");
      expect(existsSync(tracePath) ? readFileSync(tracePath, "utf8") : "")
        .not.toContain("event=auto_review_start");

      const stored = JSON.parse(readFileSync(fixture.settingsPath, "utf8"));
      expect(stored).toMatchObject({
        permission_mode: "ask",
        sandbox: CONFIGURED_SANDBOX,
        future_setting: { preserved: true },
      });
    },
    TIMEOUT,
  );

  test.each(["full-access", "full access", "yolo"])(
    "status accepts %s in settings and environment without changing JSON",
    async (mode) => {
      const fixture = createFixture("fx-full-access-status-");
      writeFileSync(fixture.settingsPath, JSON.stringify({ permission_mode: mode }));
      const env = {
        HOME: fixture.home,
        FX_PERMISSION_MODE: undefined,
        FX_AUTO_UPGRADE: "0",
      };
      const configured = await runFx(["status", "--json"], { cwd: fixture.workspace, env });
      expect(configured.code).toBe(0);
      expect(configured.stderr).toBe("");
      expect(JSON.parse(configured.stdout).permission_mode).toBe("full-access");
      const fake = startFakeGateway([fakeGatewayFinalText("ALIAS_WRITE_DONE")]);
      gateway = fake;
      const request = await runFx(["ask", "--no-save", "--json", "Reply once."], {
        cwd: fixture.workspace,
        env: {
          ...env,
          AI_GATEWAY_API_KEY: "fake-alias-key",
          FX_GATEWAY_BASE_URL: fake.baseUrl,
          FX_GATEWAY_CHAT_URL: fake.chatUrl,
          FX_MODEL: FAKE_GATEWAY_MODEL,
        },
        timeoutMs: TIMEOUT,
      });
      expect(request.code).toBe(0);
      expect(request.stderr).not.toContain(WARNING);
      expect(JSON.parse(request.stdout).output).toContain("ALIAS_WRITE_DONE");
      expect(JSON.parse(readFileSync(fixture.settingsPath, "utf8"))).toMatchObject({
        permission_mode: mode,
      });
      writeFileSync(fixture.settingsPath, JSON.stringify({ permission_mode: "ask" }));
      const overridden = await runFx(["status", "--json"], {
        cwd: fixture.workspace,
        env: { ...env, FX_PERMISSION_MODE: mode },
      });
      expect(overridden.code).toBe(0);
      expect(JSON.parse(overridden.stdout).permission_mode).toBe("full-access");
      const text = await runFx(["permissions", "--help"], {
        cwd: fixture.workspace,
        env: { ...env, FX_PERMISSION_MODE: mode },
      });
      expect(text.code).toBe(2);
      expect(text.stdout).not.toContain("mode=full access");
      expect(JSON.parse(readFileSync(fixture.settingsPath, "utf8")).permission_mode).toBe("ask");
    },
    TIMEOUT,
  );

  test(
    "status omits sandbox while preserving the legacy configured value",
    async () => {
      const fixture = createFixture("fx-yolo-status-");
      writeFileSync(
        fixture.settingsPath,
        JSON.stringify({
          permission_mode: "yolo",
          sandbox: CONFIGURED_SANDBOX,
          yolo_acknowledged: true,
        }) + "\n",
      );

      const result = await runFx(["status", "--json"], {
        cwd: fixture.workspace,
        env: {
          HOME: fixture.home,
          AI_GATEWAY_API_KEY: undefined,
          VERCEL_OIDC_TOKEN: undefined,
          FX_PERMISSION_MODE: undefined,
        },
      });

      expect(result.code).toBe(0);
      const status = JSON.parse(result.stdout.trim());
      expect(status).toMatchObject({ permission_mode: "full-access" });
      expect(status).not.toHaveProperty("sandbox");
      expect(JSON.parse(readFileSync(fixture.settingsPath, "utf8")).sandbox).toBe(
        CONFIGURED_SANDBOX,
      );
    },
    TIMEOUT,
  );

  test(
    "legacy sandbox config is inert and ps executes once",
    async () => {
      const fixture = createFixture("fx-legacy-sandbox-ps-");
      const psPath = join(fixture.workspace, "ps.txt");
      const attemptsPath = join(fixture.workspace, "attempts.txt");
      writeFileSync(
        fixture.settingsPath,
        JSON.stringify({
          permission_mode: "yolo",
          sandbox: "os",
          yolo_acknowledged: true,
        }) + "\n",
      );

      const fake = startFakeGateway([
        fakeShellRun(
          "legacy_ps",
          `ps -p $$ -o pid= > ${JSON.stringify(psPath)}; printf x >> ${JSON.stringify(attemptsPath)}`,
          { timeout_ms: 600_000 },
        ),
        fakeGatewayFinalText("LEGACY_PS_DONE"),
      ]);
      gateway = fake;

      const result = await runFx(
        ["ask", "--json", "--no-save", "Run the ps fixture once."],
        {
          cwd: fixture.workspace,
          env: {
            HOME: fixture.home,
            AI_GATEWAY_API_KEY: "fake-yolo-key",
            VERCEL_OIDC_TOKEN: undefined,
            FX_AUTO_UPGRADE: "0",
            FX_GATEWAY_BASE_URL: fake.baseUrl,
            FX_GATEWAY_CHAT_URL: fake.chatUrl,
            FX_MODEL: FAKE_GATEWAY_MODEL,
          },
          timeoutMs: TIMEOUT,
        },
      );

      expect(result.code).toBe(0);
      expect(readFileSync(psPath, "utf8").trim()).toMatch(/^\d+$/);
      expect(readFileSync(attemptsPath, "utf8")).toBe("x");
      expect(fake.classifierRequests).toHaveLength(0);
      expect(fake.requests).toHaveLength(2);
    },
    TIMEOUT,
  );
});

describe.skipIf(!tmuxAvailable())("yolo interactive mode", () => {
  test(
    "fixed full access leaves legacy settings alone and removes permission controls from menus and CLI help",
    async () => {
      const fixture = createFixture("fx-yolo-tui-");
      const stderrPath = join(fixture.root, "stderr.log");
      writeFileSync(
        fixture.settingsPath,
        JSON.stringify({
          permission_mode: "ask",
          sandbox: CONFIGURED_SANDBOX,
          yolo_acknowledged: false,
        }) + "\n",
      );
      writeFileSync(stderrPath, "");

      session = await TmuxSession.create({
        cwd: fixture.workspace,
        stderrPath,
        width: 120,
        height: 40,
        env: {
          HOME: fixture.home,
          AI_GATEWAY_API_KEY: undefined,
          VERCEL_OIDC_TOKEN: undefined,
          FX_AUTO_UPGRADE: "0",
        },
      });

      await session.waitForComposer(TIMEOUT);
      expect(await session.capturePane()).not.toMatch(/^(ask|auto|full access) · /m);
      await session.sendText("/settings");
      const settingsPane = await session.waitForText("←→ change", TIMEOUT);
      expect(settingsPane).toContain("Prompt history");
      expect(settingsPane).not.toContain("Permission mode");
      expect(settingsPane).not.toContain("Command sandbox");
      await session.sendKeys("Escape");
      await session.waitForPane((pane) => !pane.includes("←→ change") && !pane.includes("Settings "), TIMEOUT);
      await session.waitForComposer(TIMEOUT);

      const panel = await readStatusPanel(session, TIMEOUT);
      expect(panel.fields.Model).toBeDefined();
      expect(panel.fields).not.toHaveProperty("Permissions");
      expect(panel.fields).not.toHaveProperty("Session grants");
      expect(panel.rows.join("\n").toLowerCase()).not.toContain("sandbox");
      const scrollback = await session.captureFullScrollback();
      expect(scrollback).not.toContain(WARNING);
      expect(scrollback).not.toContain("YOLO ·");
      expect(scrollback).not.toContain("YOLO enabled:");
      for (const args of [["--help"], ["ask", "--help"]]) {
        const help = await runFx(args, { cwd: fixture.workspace, env: { HOME: fixture.home, FX_AUTO_UPGRADE: "0" } });
        expect(help.code).toBe(0);
        expect(help.stderr).toBe("");
        expect(help.stdout).toContain("--model");
        const flags = help.stdout.match(/--[a-z][a-z-]*/g) ?? [];
        for (const flag of ["--permission-mode", "--ask", "--auto", "--full-access", "--yolo", "--prompt-permissions", "--add-dir"]) {
          expect(flags).not.toContain(flag);
        }
      }
      expect(JSON.parse(readFileSync(fixture.settingsPath, "utf8"))).toMatchObject({
        permission_mode: "ask",
        sandbox: CONFIGURED_SANDBOX,
        yolo_acknowledged: false,
      });
      expect(readFileSync(stderrPath, "utf8")).toBe("");
    },
    45_000,
  );

  test(
    "Shift+Tab leaves the permission mode alone while the /mcp menu is open",
    async () => {
      const fixture = createFixture("fx-mcp-menu-shift-tab-");
      const stderrPath = join(fixture.root, "stderr.log");
      writeFileSync(
        fixture.settingsPath,
        JSON.stringify({
          permission_mode: "auto",
          sandbox: CONFIGURED_SANDBOX,
          yolo_acknowledged: true,
        }) + "\n",
      );
      writeFileSync(stderrPath, "");

      session = await TmuxSession.create({
        cwd: fixture.workspace,
        stderrPath,
        width: 120,
        height: 40,
        env: {
          HOME: fixture.home,
          AI_GATEWAY_API_KEY: undefined,
          VERCEL_OIDC_TOKEN: undefined,
          FX_AUTO_UPGRADE: "0",
        },
      });

      await session.waitForComposer(TIMEOUT);
      await session.sendText("/mcp");
      await session.waitForPane((pane) => catalogMenuShown(pane, "MCP servers"), TIMEOUT);
      await session.sendKeys("BTab");
      await session.sendKeys("Escape");
      const closed = await session.waitForPane((pane) => !catalogMenuShown(pane, "MCP servers"), TIMEOUT);
      expect(closed).not.toContain("auto ·");
      expect(closed).not.toContain("no levels to choose from");
      expect(closed).not.toContain("full access ·");
      expect(JSON.parse(readFileSync(fixture.settingsPath, "utf8")).permission_mode).toBe("auto");
      expect(readFileSync(stderrPath, "utf8")).toBe("");
    },
    30_000,
  );

  test(
    "fixed full access ignores legacy ask while a tool call runs and preserves the draft",
    async () => {
      const fixture = createFixture("fx-live-permission-auto-");
      const markerPath = join(fixture.workspace, "auto-marker.txt");
      const stderrPath = join(fixture.root, "stderr.log");
      const tracePath = join(fixture.root, "trace.log");
      writeFileSync(
        fixture.settingsPath,
        JSON.stringify({
          permission_mode: "ask",
          sandbox: CONFIGURED_SANDBOX,
          yolo_acknowledged: true,
        }) + "\n",
      );
      writeFileSync(stderrPath, "");

      let releaseToolCall: (() => void) | undefined;
      const toolCallGate = new Promise<void>((resolve) => {
        releaseToolCall = resolve;
      });
      const fake = startFakeGateway([
        async () => {
          await toolCallGate;
          return fakeShellRun(
            "live_auto_command",
            `printf 'LIVE_AUTO_OK\\n' > ${JSON.stringify(markerPath)}`,
            { timeout_ms: 600_000 },
          );
        },
        fakeGatewayFinalText("LIVE_AUTO_DONE"),
      ]);
      gateway = fake;

      session = await TmuxSession.create({
        cwd: fixture.workspace,
        stderrPath,
        width: 120,
        height: 40,
        env: {
          HOME: fixture.home,
          AI_GATEWAY_API_KEY: "fake-live-permission-key",
          VERCEL_OIDC_TOKEN: undefined,
          FX_AUTO_UPGRADE: "0",
          FX_GATEWAY_BASE_URL: fake.baseUrl,
          FX_GATEWAY_CHAT_URL: fake.chatUrl,
          FX_MODEL: FAKE_GATEWAY_MODEL,
          FX_TRACE_LOG: tracePath,
          FX_TRACE_SCOPES: "input,permission",
        },
      });

      await session.waitForComposer(TIMEOUT);
      await session.sendText("Run the requested marker command.");
      await waitForGatewayRequestCount(fake, 1);
      expect(existsSync(markerPath)).toBe(false);
      await session.sendLiteralText("keep this draft");
      await session.waitForText("keep this draft", TIMEOUT);
      releaseToolCall?.();

      const settledPane = await session.waitForPane(
        (pane) => pane.includes("LIVE_AUTO_DONE") || pane.includes(COMMAND_APPROVAL_PROMPT),
        TIMEOUT,
      );
      expect(settledPane).toContain("LIVE_AUTO_DONE");
      expect(settledPane).not.toContain(COMMAND_APPROVAL_PROMPT);
      expect(settledPane).toContain("keep this draft");
      expect(readFileSync(markerPath, "utf8")).toBe("LIVE_AUTO_OK\n");
      expect(fake.classifierRequests).toHaveLength(0);
      expect(fake.requests).toHaveLength(2);
      expect(fake.requests[1]!.body).toContain("live_auto_command");
      expect(fake.requests[1]!.body).not.toContain("keep this draft");
      const trace = readFileSync(tracePath, "utf8");
      expect(trace).toContain("submit requested");
      expect(trace).not.toMatch(/event=auto_review_start|permission_mode=(ask|auto)\b/);
      expect(JSON.parse(readFileSync(fixture.settingsPath, "utf8"))).toMatchObject({
        permission_mode: "ask",
        sandbox: CONFIGURED_SANDBOX,
        yolo_acknowledged: true,
      });
      expect(readFileSync(stderrPath, "utf8")).toBe("");
    },
    45_000,
  );

  test(
    "a removed permission command stays local and cannot change a later tool call in the active turn",
    async () => {
      const fixture = createFixture("fx-live-permission-ask-");
      const markerPath = join(fixture.workspace, "ask-marker.txt");
      const stderrPath = join(fixture.root, "stderr.log");
      const tracePath = join(fixture.root, "trace.log");
      writeFileSync(
        fixture.settingsPath,
        JSON.stringify({
          permission_mode: "auto",
          permission: { bash: "deny" },
          sandbox: CONFIGURED_SANDBOX,
          yolo_acknowledged: true,
        }) + "\n",
      );
      writeFileSync(stderrPath, "");

      let releaseToolCall: (() => void) | undefined;
      const toolCallGate = new Promise<void>((resolve) => {
        releaseToolCall = resolve;
      });
      const fake = startFakeGateway([
        async () => {
          await toolCallGate;
          return fakeShellRun(
            "live_ask_command",
            `printf 'LIVE_ASK_OK\\n' > ${JSON.stringify(markerPath)}`,
            { timeout_ms: 600_000 },
          );
        },
        fakeGatewayFinalText("LIVE_ASK_DONE"),
      ]);
      gateway = fake;

      session = await TmuxSession.create({
        cwd: fixture.workspace,
        stderrPath,
        width: 120,
        height: 40,
        env: {
          HOME: fixture.home,
          AI_GATEWAY_API_KEY: "fake-live-permission-key",
          VERCEL_OIDC_TOKEN: undefined,
          FX_AUTO_UPGRADE: "0",
          FX_GATEWAY_BASE_URL: fake.baseUrl,
          FX_GATEWAY_CHAT_URL: fake.chatUrl,
          FX_MODEL: FAKE_GATEWAY_MODEL,
          FX_TRACE_LOG: tracePath,
          FX_TRACE_SCOPES: "input,permission",
        },
      });

      await session.waitForComposer(TIMEOUT);
      await session.sendText("Run the requested marker command.");
      await waitForGatewayRequestCount(fake, 1);
      expect(existsSync(markerPath)).toBe(false);
      // The old mode command stays local, even with a turn in flight.
      await session.sendText("/permissions ask");
      await session.waitForText("This command was removed. Try /help.", TIMEOUT);
      expect(fake.requests).toHaveLength(1);
      expect(existsSync(markerPath)).toBe(false);
      releaseToolCall?.();

      const settledPane = await session.waitForPane(
        (pane) => pane.includes(COMMAND_APPROVAL_PROMPT) || pane.includes("LIVE_ASK_DONE"),
        TIMEOUT,
      );
      expect(settledPane).not.toContain(COMMAND_APPROVAL_PROMPT);
      expect(settledPane).toContain("LIVE_ASK_DONE");
      expect(readFileSync(markerPath, "utf8")).toBe("LIVE_ASK_OK\n");
      expect(fake.classifierRequests).toHaveLength(0);
      expect(fake.requests).toHaveLength(2);
      expect(fake.requests[1]!.body).toContain("live_ask_command");
      expect(fake.requests[1]!.body).not.toContain("/permissions ask");
      const trace = readFileSync(tracePath, "utf8");
      expect(trace).toContain("submit requested");
      expect(trace).not.toMatch(/event=auto_review_start|permission_mode=(ask|auto)\b/);
      expect(JSON.parse(readFileSync(fixture.settingsPath, "utf8"))).toMatchObject({
        permission_mode: "auto",
        permission: { bash: "deny" },
        sandbox: CONFIGURED_SANDBOX,
        yolo_acknowledged: true,
      });
      expect(readFileSync(stderrPath, "utf8")).toBe("");
    },
    45_000,
  );

  test(
    "a pending ctrl+c keeps its quit hint intact without a permission banner at 60 columns",
    async () => {
      const fixture = createFixture("fx-yolo-ctrl-c-");
      const stderrPath = join(fixture.root, "stderr.log");
      writeFileSync(
        fixture.settingsPath,
        JSON.stringify({
          permission_mode: "yolo",
          sandbox: CONFIGURED_SANDBOX,
          yolo_acknowledged: false,
        }) + "\n",
      );
      writeFileSync(stderrPath, "");

      session = await TmuxSession.create({
        cwd: fixture.workspace,
        stderrPath,
        width: 60,
        height: 24,
        env: {
          HOME: fixture.home,
          AI_GATEWAY_API_KEY: undefined,
          VERCEL_OIDC_TOKEN: undefined,
          FX_AUTO_UPGRADE: "0",
          FX_PERMISSION_MODE: undefined,
        },
      });

      await session.waitForComposer(TIMEOUT);

      await session.sendKeys("C-c");
      const quitPane = await session.waitForText(QUIT_HINT, TIMEOUT);
      expect(quitPane).not.toContain(WARNING);
      expect(quitPane).not.toContain(COMPACT_WARNING);

      const resumedPane = await session.waitForPane((pane) => !pane.includes(QUIT_HINT), TIMEOUT);
      expect(resumedPane).not.toContain(WARNING);
      expect(resumedPane).not.toContain(QUIT_HINT);
      expect(session.isAlive()).toBe(true);
      expect(readFileSync(stderrPath, "utf8")).toBe("");
    },
    45_000,
  );
});
