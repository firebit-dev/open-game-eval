type FIXME<T> = any

export type Action = {
	command: string,
	arguments: {
		code: string?,
		[any]: any?,
	},
}

export type EvalStorage = {
	getAll: () -> { [string]: any },
	get: (key: string) -> any,
	set: (key: string, value: any) -> (),
	setList: (list: { string }) -> (),
	getList: () -> { string },
}

export type Message = {
	role: ("user" | "assistant")?,
	request_id: string?,
	requestId: string?,
	content: string?,
	actions: { Action }?,
}

export type CustomLog = {
	message: string,
	messageType: Enum.MessageType,
	timestamp: number,
}

export type CustomLogService = {
	GetLogHistory: (CustomLogService) -> { CustomLog },
}

export type Check = (CustomLogService, { Action }, EvalStorage?) -> ()
export type Checks = Check | { Check }

-- FIXME: Luau can't union indexed types at different depths.
type PromptObject = { { FIXME<Message> } }
type PromptString = { string }
export type Prompt = PromptObject | PromptString

export type BaseEval = {
	prompt: Prompt,
	tool: ("code_runner" | "game_iteration")?,
	tags: { string }?,
	place: string?,
	difficulty: ("easy" | "medium" | "hard")?,
	disable: boolean?,

	-- list of tool names expected to be called by Assistant
	expected_tool_calls: { string }?,

	-- optional identifier for the eval scenario
	scenario_name: string?,

	-- minimal set of scripts the assistant is expected to access to pass this eval
	expected_script_instances: { string }?,
	-- minimal set of non-script instances the assistant is expected to access to pass this eval
	expected_non_script_instances: { string }?,

	-- optional function to set up environment and provide context
	setup: ((evalStorage: EvalStorage?) -> ())?,

	-- `request` is table with raw response from the Assistant. Can be used to verify
	-- correctness of output: tool trajectory, usage of Destroy in code, etc
	-- this argument would be unused by vast majority of evals
	-- Code to be run in "Studio" mode right after Assistant executed its actions
	-- use assert to check for scene correctnes
	check_scene: Checks?,

	-- function to test if objects perform as expected if game is started
	-- DEPRECATED: use runConfig instead, which has closer parity to the real environment
	check_game: Checks?,

	-- reference implementation of the eval
	reference: (EvalStorage?) -> ()?,

	-- code and checks that can be run on the server and on individual clients
	runConfig: {
		serverCheck: Check?,
		clientChecks: { Check }?,
	}?,

	-- the play test's player gets the signed-in account's avatar instead of the plain default character
	load_character_appearance: boolean?,

	-- use this to avoid making network requests via GetObjectsAsync for assets like trees and npcs
	includeAssets: { string }?,

	-- adds linting for misspelled/invalid fields
	[any]: { __RESTRICTED__: boolean },
}

export type MCPModel = "claude" | "gemini" | "openai" | "roblox" | "test"
export type ProcessArgs = {
	eval: string,
	codeSource: string,
	evalVerbose: string,
	promptNumber: string,
	mcpModel: MCPModel,
	timeout: number,
}

return nil
