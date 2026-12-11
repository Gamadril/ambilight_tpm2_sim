-- require("lldebugger").start()

local HOST, PORT = ...
local socket = require("socket")
local udp = socket.udp()

udp:settimeout()
udp:setsockname(HOST, PORT)

local channel = love.thread.getChannel("server")

-- reads frame_size bytes of GRB data starting at offset into a list of {r, g, b}
local function parse_leds(data, offset, frame_size)
	local leds = {}
	for index = offset, offset + frame_size - 3, 3 do
		leds[#leds + 1] = {
			r = string.byte(data, index + 1),
			g = string.byte(data, index),
			b = string.byte(data, index + 2),
		}
	end
	return leds
end

-- TPM2.net frames split over several packets are collected here until complete
local parts = {}
local parts_received = 0

while true do
	local data, msg = udp:receive()
	if not data then
		error("Unknown network error: " .. tostring(msg))
	end

	local h1, h2, size_hi, size_lo = string.byte(data, 1, 4)
	local frame_size = (size_hi or 0) * 0x100 + (size_lo or 0)

	if h1 == 0xC9 and h2 == 0xDA then
		-- TPM2: whole frame in one packet
		channel:push(parse_leds(data, 5, frame_size))
	elseif h1 == 0x9C and h2 == 0xDA then
		-- TPM2.net: packet number and total count, frame complete after the last part
		local packet_number, packets_total = string.byte(data, 5, 6)
		if packet_number == 1 then
			parts = {}
			parts_received = 0
		end
		if parts[packet_number] == nil then
			parts_received = parts_received + 1
		end
		parts[packet_number] = parse_leds(data, 7, frame_size)

		if parts_received == packets_total then
			local leds = {}
			for i = 1, packets_total do
				for _, led in ipairs(parts[i] or {}) do
					leds[#leds + 1] = led
				end
			end
			channel:push(leds)
			parts = {}
			parts_received = 0
		end
	end
end
