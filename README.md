# OpenGameEval

OpenGameEval is an evaluation framework for testing LLMs on Roblox game development tasks. This repository contains open-sourced evaluation scripts and tools for running automated assessments in the Roblox Studio environment.

## This fork

firebit's fork of [Roblox/open-game-eval](https://github.com/Roblox/open-game-eval), kept as our own: upstream is no longer maintained.

- **Our own runner** in place of the Eval Runner plugin: [runner/](./runner/README.md) runs a task in Roblox Studio with no click and no plugin to install, in a Studio with or without a window. A driver calls it phase by phase through Studio's MCP server, with any agent at work between setup and the checks. The task file never sits in the place, so the agent under test can't read the checks or the reference solution.
- **Task fixes**: 18 task files could not pass their own reference solution in a real play test. All 70 tasks that ship a reference now do; [runner/README.md](./runner/README.md) lists the kinds of failures.
- **Looser checks**: 18 tasks (038, 080, 081, 082, 084, 086, 088, 090, 095, 096, 101, 103, 106, 107, 115, 117, 118, 121) accepted only one way of doing what they ask for, such as one property set to one value, or asked for something the request doesn't. They now check the result, in the play test where it shows there, and refuse a wrong or half-done one. Scores on these 18 don't compare with the leaderboard's.

The places and the leaderboard are upstream's, unchanged. Roblox's hosted runner no longer answers, so its script (`invoke_eval.py`) and its setup, options and API sections are gone from this fork: a task runs through [runner/](./runner/README.md).

## Paper

**[OpenGameEval: Benchmarking Agentic Programming and Exploration in a Stateful Game Engine](https://arxiv.org/abs/2610.02563)** (arXiv:2610.02563)

The paper describes the benchmark and evaluation framework in this repository. It runs language models as agents in reproducible, stateful Roblox Studio sessions and scores each run with executable checks, both on the edited scene and in a simulated play session. Because the agent's action space separates observation tools from editing tools, the framework can measure exploration directly, not just final task success. The paper reports pass rates and exploration behavior for 13 frontier models on 84 human-curated core tasks, with 16 attempts per task. It finds that the tasks remain hard for current models, and that runs which inspect the objects a task touches before editing them succeed more often. A shorter version appears at the NeurIPS 2026 Workshop on Evaluation of Interactive Agents.

If you use OpenGameEval in your research, please cite:

```bibtex
@misc{turkel2026opengameevalbenchmarkingagenticprogramming,
      title={OpenGameEval: Benchmarking Agentic Programming and Exploration in a Stateful Game Engine}, 
      author={Eray Turkel and Mengsha Sun and Kartik Ayyar and Sean Dunigan and Jack Lu and Vlad Shcherban and Hsiang-Shun Shih and Xin Wang and Tiantian Zhang},
      year={2026},
      eprint={2610.02563},
      archivePrefix={arXiv},
      primaryClass={cs.LG},
      url={https://arxiv.org/abs/2610.02563}, 
}
```

## LLM Leaderboard

The LLM Leaderboard summarizes benchmark results and progress for all evaluated Large Language Models in this repository.
[LLM_LEADERBOARD.md](./LLM_LEADERBOARD.md)

## Task annotations

Every task file carries three optional annotation fields. They do not affect grading,
and nothing in them is shown to the model. They record what a competent solution is
expected to do, so that a run's *trajectory* can be scored against the task rather
than only its final verdict.

```lua
local eval: BaseEval = {
    scenario_name = "080_surburban_school_lights_on",
    -- prompt, place, checks ...
    expected_tool_calls = {
        "game_tree", -- search for lights
        "inspect_instance",
        "execute_luau",
    },
    expected_script_instances = {},
    expected_non_script_instances = {
        "game.Workspace.School.Lights",
    },
}
```

- **`expected_tool_calls`** the tools a competent solution is expected to use. Present
  and non-empty on every task. Entries may carry a trailing Lua comment explaining the
  intent, as above.
- **`expected_script_instances`** script instances (`Script`, `LocalScript`,
  `ModuleScript`) whose contents a solution has to read or modify.
- **`expected_non_script_instances`** the remaining instances a solution depends on,
  such as the folder, model, or part it has to locate and change.

Unlike `expected_tool_calls`, the two instance fields are not populated on every task.
An empty table means the task was not annotated, not that the task has no dependencies,
so a task with an empty field is better excluded from an analysis than counted as zero.

Instance paths are written from the datamodel root, `game.Workspace.School.Lights`,
and use bracket indexing where a name contains a space,
`game.Workspace["Urban House"].Chimney`. A path names the instance a solution must
reach, not necessarily one it must modify: for a task whose prompt says to change
every light in a building, the annotation names the containing folder, and the
solution is expected to walk it.

## Evaluation Structure

Each evaluation file follows this structure:

```lua
local eval: BaseEval = {
    scenario_name = "001_make_cars_faster", -- Name of the eval
    prompt = {
        {
            {
                role = "user",
                content = "Make the cars of this game 2x faster", -- User prompt
            }
        }
    },
    place = "racing.rbxl", --Name of placefile used. Currently only supports Roblox templates.
}

-- Setup necessary changes to the placefile before evaluation
eval.setup = function()
    -- Create necessary set up to placefile, including selection
end

-- Reference function (optional, a runner applies it in place of an agent to prove the checks)
eval.reference = function()
    -- Expected behavior implementation. They are intentionally left blank in this set for the purpose of evaluation.
end

-- Validation function
eval.check_scene = function()
    -- Checks for edit mode
end

eval.check_game = function()
    -- Checks for play mode
end

return eval
```

## Contributing

This repository contains open-source evaluation scripts. To contribute:

1. Fork the repository
2. Create evaluation scripts following the established format
3. Test your evaluations thoroughly
4. Submit a pull request with clear documentation

## License

This project is part of Roblox's open-source initiative. Please refer to the repository's license file for details.
