--------------------------- MODULE SessionDelete ---------------------------
\* SessionPicker.askDelete pins an ID. confirmDeleteSession checks it again.
\* Manager.lockDeleteFamily holds all writer locks before the first rename.
CONSTANT Bug
VARIABLES phase, selected, target, held, locked, removed
vars == <<phase, selected, target, held, locked, removed>>
Rows == {"current", "other", "third"}
Family(id) == IF id = "other" THEN {id, "child"} ELSE {id}
All == Rows \cup {"child"}

Init == /\ phase = "list" /\ selected \in Rows /\ target = "none"
        /\ held = {"current"} /\ locked = {} /\ removed = {}

Refresh == /\ phase \in {"list", "ask"} /\ selected' \in Rows
           /\ UNCHANGED <<phase, target, held, locked, removed>>
Ask == /\ phase = "list" /\ selected # "current"
       /\ phase' = "ask" /\ target' = selected
       /\ UNCHANGED <<selected, held, locked, removed>>
Cancel == /\ phase = "ask" /\ phase' = "list" /\ target' = "none"
          /\ UNCHANGED <<selected, held, locked, removed>>
Enter == /\ phase = "ask" /\ selected = target /\ phase' = "worker"
         /\ UNCHANGED <<selected, target, held, locked, removed>>
Writer == /\ \E id \in All \ (locked \cup removed \cup {"current"}) :
               held' = IF id \in held THEN held \ {id} ELSE held \cup {id}
          /\ UNCHANGED <<phase, selected, target, locked, removed>>
Acquire == /\ phase = "worker" /\ locked # Family(target)
           /\ \E id \in Family(target) \ locked :
                 IF id \in held
                 THEN /\ phase' = "refused" /\ locked' = {}
                 ELSE /\ phase' = "worker" /\ locked' = locked \cup {id}
           /\ UNCHANGED <<selected, target, held, removed>>
Trash == /\ phase = "worker"
         /\ locked = Family(target) \/ (Bug /\ locked # {})
         /\ removed' = locked /\ locked' = {} /\ phase' = "done"
         /\ UNCHANGED <<selected, target, held>>
Next == Refresh \/ Ask \/ Cancel \/ Enter \/ Writer \/ Acquire \/ Trash
Spec == Init /\ [][Next]_vars
SafeDelete == /\ removed \cap held = {}
              /\ removed = {} \/ (removed = Family(target) /\ target = selected)
=============================================================================
