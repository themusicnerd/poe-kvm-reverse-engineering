#!/usr/bin/env node
'use strict'

const dgram = require('dgram')
const { spawn } = require('child_process')

function usage() {
	console.error(`Usage:
  node scripts/ikvm_ffplay_bridge.js --channel 21 --play
  node scripts/ikvm_ffplay_bridge.js --channel 22 --play
  node scripts/ikvm_ffplay_bridge.js --group 224.0.200.121 --port 12446 --play
  node scripts/ikvm_ffplay_bridge.js --channel 21 > stream.h264

Options:
  --channel <n>      iKVM channel number. Channel 21 maps to 224.0.200.121:12446.
  --group <ip>       Multicast group to join.
  --port <n>         UDP port to bind.
  --interface <ip>   Optional local interface IP for multicast membership.
  --play             Spawn ffplay and pipe the decoded H.264 elementary stream to it.
  --ffplay <path>    ffplay binary path. Defaults to ffplay.
  --help             Show this help.
`)
}

function readArgs(argv) {
	const args = {
		channel: undefined,
		group: undefined,
		port: undefined,
		iface: undefined,
		play: false,
		ffplay: 'ffplay',
	}

	for (let i = 0; i < argv.length; i++) {
		const arg = argv[i]
		if (arg === '--help' || arg === '-h') {
			usage()
			process.exit(0)
		} else if (arg === '--play') {
			args.play = true
		} else if (arg === '--channel') {
			args.channel = Number(argv[++i])
		} else if (arg === '--group') {
			args.group = argv[++i]
		} else if (arg === '--port') {
			args.port = Number(argv[++i])
		} else if (arg === '--interface') {
			args.iface = argv[++i]
		} else if (arg === '--ffplay') {
			args.ffplay = argv[++i]
		} else {
			console.error(`Unknown option: ${arg}`)
			usage()
			process.exit(2)
		}
	}

	if (Number.isFinite(args.channel)) {
		args.group ??= `224.0.200.${100 + args.channel}`
		args.port ??= 12425 + args.channel
	}

	if (!args.group || !Number.isFinite(args.port)) {
		usage()
		process.exit(2)
	}

	return args
}

function startOutput(args) {
	if (!args.play) return process.stdout

	const ffplay = spawn(args.ffplay, [
		'-fflags',
		'nobuffer',
		'-flags',
		'low_delay',
		'-probesize',
		'32',
		'-analyzeduration',
		'0',
		'-f',
		'h264',
		'-i',
		'pipe:0',
	])

	ffplay.stderr.pipe(process.stderr)
	ffplay.on('exit', (code, signal) => {
		console.error(`ffplay exited${signal ? ` by ${signal}` : ''}${code === null ? '' : ` with code ${code}`}`)
		process.exit(code ?? 1)
	})

	return ffplay.stdin
}

const args = readArgs(process.argv.slice(2))
const output = startOutput(args)
const socket = dgram.createSocket({ type: 'udp4', reuseAddr: true })

let buffered = null
let videoPackets = 0
let audioPackets = 0
let bytesOut = 0

socket.on('listening', () => {
	socket.setBroadcast(true)
	socket.setMulticastTTL(128)
	if (args.iface) socket.addMembership(args.group, args.iface)
	else socket.addMembership(args.group)
	console.error(`Listening for iKVM stream on ${args.group}:${args.port}`)
})

socket.on('message', (packet) => {
	if (packet.length <= 16) return

	const packetType = packet.readUInt8(1)
	const marker = packet.readUInt8(3)
	const payload = packet.subarray(16)

	if (packetType === 5) {
		audioPackets++
		return
	}

	videoPackets++

	if (marker !== 1) {
		buffered = buffered ? Buffer.concat([buffered, payload]) : payload
		return
	}

	const frame = buffered ? Buffer.concat([buffered, payload]) : payload
	buffered = null
	bytesOut += frame.length
	output.write(frame)
})

socket.on('error', (error) => {
	console.error(`UDP error: ${error.message}`)
	process.exit(1)
})

setInterval(() => {
	console.error(`video_packets=${videoPackets} audio_packets=${audioPackets} h264_bytes=${bytesOut}`)
}, 5000).unref()

process.on('SIGINT', () => {
	try {
		socket.dropMembership(args.group, args.iface)
	} catch (_error) {
		// The socket may not have joined yet.
	}
	socket.close()
	if (output !== process.stdout) output.end()
	process.exit(0)
})

socket.bind(args.port)
