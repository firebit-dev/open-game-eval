# Runner

Runs one OpenGameEval task in Roblox Studio with no click and no plugin to install, in a Studio with or without a window.

- `Runner.luau`: the runner, one module. Its header is the reference for the phases and the results.
- `EvalUtils/`: the modules the task files require from `game.LoadedCode.EvalUtils`.

Nothing in here starts by itself. A **driver** calls the runner, phase by phase, with plugin-level Luau in the DataModel each phase belongs to. Studio's MCP server does that with `execute_luau` and its `datamodel_type` (`Edit`, `Server`, `Client`); a plugin or the command bar can do the same.

## One run

The driver picks a random token for the run and puts the two folders in the place the first time it calls a DataModel:

```lua
-- game.LoadedCode (a Folder) holds EvalUtils (a Folder of ModuleScripts) and Runner (a ModuleScript)
return require(game.LoadedCode.Runner).run(token, phase, options, wait)
```

The first call of a phase starts it. Every call waits up to `wait` seconds and answers the phase's result as a JSON string, or `running`: call again with `options` nil until the result comes.

| Step | DataModel | Call | What happens |
|------|-----------|------|--------------|
| 1 | Edit | `run(token, "setup", { name = ..., source = ... })` | The task file is loaded from `source` and its `setup()` runs. |
| 2 | Edit | nothing | The work under test: an AI agent edits the place. A do-nothing run skips this. See below. |
| 3 | Edit | `run(token, "check", { reference = false })` | `check_scene` runs. With `reference = true` the task's own `reference()` runs first, in place of step 2. |
| 4 | | start a play test (`start_stop_play`) | Only when the check result says `server` is true or `clients` is 1. |
| 5 | Server | `run(token, "play", { name = ..., source = ... })` | `check_game` and `runConfig.serverCheck`. |
| 6 | Client | `run(token, "play", { name = ..., source = ... })` | `runConfig.clientChecks[1]`. Start both sides before waiting for either: a server check may wait for what a client check does. The Client has no `game.LoadedCode` until the driver puts it there. |
| 7 | | stop the play test | |

A result is `{ phase, side, checks, passes, fails, failures, error }`: `failures` holds the messages of the failed checks, `error` what broke outside a check. The task passed when no result has a failed check or an error; a run in which no check ran at all proves nothing.

## The agent's turn

The answer of `setup` has what an agent needs: `prompt`, the task's request as one text, and `clients`, how many client checks the task has (over 1: open the place in a Studio with a window before the agent starts). Then:

- Take the runner out of sight while the agent works, or it learns that it is tested: `_G.loadedCode = game.LoadedCode; game.LoadedCode.Parent = nil`. The runner keeps its state. Put it back with `_G.loadedCode.Parent = game` before `check`.
- Give the agent the place through Studio's MCP server and nothing else of this repository: no checkout, no web.
- A task that says "this" means the selection `setup()` made (`Selection:Get()` in Edit). Two tasks hold their request as the JSON text of a message.
- Stop the play test the agent may have left running, then go on with step 3 in the same Studio session.

## A play test with several players

A task with more than one client check (`clients` over 1 in the check result) needs that many players. Play has one, and a Studio with no window refuses to start a test with more. In a Studio with a window, replace steps 4 to 7 with one call in Edit:

```lua
return require(game.LoadedCode.Runner).run(token, "scripted", { name = ..., source = ..., clients = 2 }, wait)
```

The runner starts the test through `StudioTestService`, the play test's own scripts run every side's checks and the answer is `{ phase, side, parts }`, one result a side.

## What the runner keeps out of the place

- The task file. It holds the checks and the reference solution, so it travels with the calls and is never parented: an agent that searches the place finds neither. (`scripted` is the exception: by then the agent is done.)
- The later phases. Each needs the token of the first call.

What it does put there: `game.LoadedCode`, and before a play test `StarterPlayer.LoadCharacterAppearance = false` (the plain default character on every machine, not the avatar of whoever is signed in; a task that checks the avatar sets `load_character_appearance = true`) and `StarterPlayer.EnableMouseLockOption = false` (Shift Lock swallows LeftShift on a machine whose Roblox settings turn it on, so a check that presses it passed on one machine and failed on the next), and the tag `OpenGameEvalAdded` on every instance the place gained since the task was loaded. A task that compares the place with a snapshot takes the snapshot when it is loaded, and the play test loads it again, after the edits: there `utils_he.table_difference` reads the tag.

## When a reference fails its own checks

The tasks were written for Roblox's hosted runner. Going by what they assume (a `LocalPlayer` in a server check, state from edit time still alive in the play checks), it ran the play checks in the place's own DataModel, with no real client. Run every task's reference before scoring anything on it; so far the failures were of these kinds:

- The reference adds its fix beside the broken thing instead of replacing it, and the two fight (two scripts on one remote, two wells at random spots). The reference has to remove or disable the broken one.
- A check waits a fixed second or less for something the client reports: a touch, a fall, a teleport. Poll for several seconds instead.
- A script in the task runs for some seconds from server start. A play test takes longer than that to reach the checks.
- A reference leaves a helper in the Workspace (a template to clone) that the check then counts as the real thing.
- `Players.LocalPlayer` in a server check, or a snapshot of the place taken when the task is loaded (see Notes).

A failure message that says what it measured (distances, positions) finds the cause in one run.

## Notes

- One task a Studio session: the runner keeps a phase's result, and `setup()` changes the place.
- A check that times the game starts only after the players have a character and 30 frames in a row took under 0.1 s. The first frames of a play test stall.
- A check that times physics adds up `RunService.PreSimulation`'s delta time on the server, after `SetNetworkOwner(nil)` on the part it times. On a loaded machine physics falls behind the clock: a swing of 1.6 s took 3.7 s by `os.clock()` and still 1.6 s in simulated time.
- A `ClickDetector` can be clicked with no window: a virtual mouse of `UserInputService:CreateVirtualInput()` moved onto the part first (`SendMousePosition`), then the button half a second later. A click without the move before it can be lost.
- A play check's third argument is a storage whose `isStudio` is true: a real play test, where the game's scripts already hold the player's first character.
- A play test's server has no `Players.LocalPlayer`. A server check takes `Players:GetPlayers()[1]`.
- `run` is the whole interface. `scriptedServer` and `scriptedClient` are what the scripts of a `scripted` play test call.
