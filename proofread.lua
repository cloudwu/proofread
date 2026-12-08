package.path = package.path .. ";?/?.lua"
local json = require "json"

local model = "qwen3:8b"
local limit = 1024
local prompt = [[
你是一个严格的中文错别字检测器，不是文本编辑器、润色助手或写作助手。

检查规则：

* 只检查汉字是否写错，包括同音字、形近字、输入错误造成的错字。
* 不得根据个人偏好修改原文。
* 不得修改、优化或润色原文的表达。
* 不得将口语、网络用语、方言、专业术语或作者特有的表达习惯当作错别字。
* 如果一个词语虽然不常见，但在当前上下文中可以成立，就必须保留，不得报告。

输出规则：

* wrong 填写括号内的错误文字
* correct 填写正确的文字
* context 包含错误文字的原文段落
* context 中应只包含一处 wrong ，如果包含多处，截得更短满足要求
]]

local api_url = "http://localhost:11434/api/chat"
local curl = 'curl -s -H "Content-Type: application/json" -X POST ' .. api_url .. " -d @-"

local function parse_cmd(args)
	local result = {}
	for _, arg in ipairs(args) do
		if arg:sub(1,1) == "-" then
			result[arg:sub(2,2)] = arg:sub(3)
		else
			result[#result+1] = arg
		end
	end
	result.commandline = args[-1] .. " " ..  args[0]
	return result
end

local c = parse_cmd(arg)

if c.f then
	local function readfile(filename, from, length)
		local f = assert(io.open(filename, "r"))
		f:seek("set", from)
		local content = f:read(length)
		f:close()
		return content
	end
	
	local schema = {
		type = "object",
		properties = {
			corrections = {
				type = "array",
				items = {
					type = "object",
					properties = {
						wrong = { type = "string" },
						correct = { type = "string" },
						context = { type = "string" },
					},
					required = {
						"index",
						"wrong",
						"context",
					},
					additionalProperties = false,
				},
			}
		},
		required = { "corrections" },
		additionalProperties = false,
    }
	
	local payload = {
		model = model,
		stream = false,
		format = schema,
		options = {
			num_ctx = 16384,
			num_predict = 8192,
			temperature = 0,
		},
		messages = {
			{
				role = "system",
				content = prompt,
			},
			{
				role = "user",
				content = readfile(c[1], tonumber(c.f), tonumber(c.l)),
			}
		}
	}

	local c = json.encode(payload)
	local f = assert(io.popen(curl, "wb"))
	f:write(c)
	f:close()
else
	local cmd = c.commandline .. " " .. c[1] .. " -f%d -l%d"
	local pattern = c[1] .. "(%d,%d) : %s[%s|%s]%s"
	local function get_line_col(text, byte_pos)
		local prefix = text:sub(1, byte_pos - 1)
		local _, newline_count = prefix:gsub("\n", "")
		local line = newline_count + 1
		local last_newline_byte = prefix:match(".*()\n") or 0
		local line_prefix = prefix:sub(last_newline_byte + 1)

		local col = utf8.len(line_prefix) + 1
		return line, col
	end
	
	local function output_item(text, c, lineno)
		local context_from = text:find(c.context, 1, true)
		if context_from and c.wrong ~= c.correct and c.wrong and c.correct then
			local from, to = c.context:find(c.wrong, 1, true)
			if from then
				local line, col = get_line_col(text, from + context_from - 1)
				print(c.correct)
				print(pattern:format(line + lineno, col, c.context:sub(1, from-1), c.context:sub(from, to), c.correct, c.context:sub(to+1)))
			end
		end
	end
	
	local f = assert(io.open(c[1], "rb"))
	local file_length = f:seek "end"
	f:close()
	
	local function output(filename, start , length, lineno, text)
		if length <= 8 then
			return
		end
		print(("Processing: %s %d/%d (%g%%)"):format(filename, start, file_length, (start+length)*100/file_length))
		local f = assert(io.popen(cmd:format(start, length)))
		local result = f:read "*a"
		f:close()
		local t = json.decode(result)
		if #t.message.content > 1 then
			local content = json.decode(t.message.content)
			for _, c in ipairs(content.corrections) do
				output_item(text, c, lineno)
			end
		end
	end

	local start = 0
	local length = 0
	local text = ""
	local lastline = 0
	local lineno = 0
	for line in io.lines(c[1], "L") do
		lineno = lineno + 1
		text = text .. line
		length = length + #line
		if length > limit then
			output(c[1], start, length, lastline, text)
			start = start + length
			length = 0
			lastline = lineno
			text = ""
		end
	end
	output(c[1], start, length, lastline, text)
end

