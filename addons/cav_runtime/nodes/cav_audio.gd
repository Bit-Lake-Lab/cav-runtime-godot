class_name CavAudio
extends RefCounted
## Between Godot's sounds and the WAV files [method CavRuntime.transcribe] takes and
## [member CavTask.audio] holds.


## The WAV file of a 16-bit recording, such as [method AudioEffectRecord.get_recording] returns.
## Empty for another format.
static func to_wav(sound: AudioStreamWAV) -> PackedByteArray:
	if not sound or sound.format != AudioStreamWAV.FORMAT_16_BITS:
		push_error("CavAudio: only 16-bit sounds")
		return PackedByteArray()
	var channels := 2 if sound.stereo else 1
	var head := StreamPeerBuffer.new()
	head.put_data("RIFF".to_ascii_buffer())
	head.put_u32(36 + sound.data.size())
	head.put_data("WAVEfmt ".to_ascii_buffer())
	head.put_u32(16)
	head.put_u16(1)
	head.put_u16(channels)
	head.put_u32(sound.mix_rate)
	head.put_u32(sound.mix_rate * channels * 2)
	head.put_u16(channels * 2)
	head.put_u16(16)
	head.put_data("data".to_ascii_buffer())
	head.put_u32(sound.data.size())
	return head.data_array + sound.data


## A sound to play from a WAV file: 16-bit, or 32-bit float.
static func from_wav(wav: PackedByteArray) -> AudioStreamWAV:
	if wav.size() < 44 or wav.slice(0, 4).get_string_from_ascii() != "RIFF":
		push_error("CavAudio: not a WAV file")
		return null
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	var bits := 16
	var at := 12
	while at + 8 <= wav.size():
		var chunk := wav.slice(at, at + 4).get_string_from_ascii()
		var size := wav.decode_u32(at + 4)
		at += 8
		if chunk == "fmt ":
			sound.stereo = wav.decode_u16(at + 2) == 2
			sound.mix_rate = wav.decode_u32(at + 4)
			bits = wav.decode_u16(at + 14)
		elif chunk == "data":
			var samples := wav.slice(at, mini(at + size, wav.size()))
			sound.data = _from_float(samples) if bits == 32 else samples
			break
		at += size + size % 2
	if bits != 16 and bits != 32:
		push_error("CavAudio: a WAV file of %d bits" % bits)
		return null
	return sound


static func _from_float(samples: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	@warning_ignore("integer_division")
	var count := samples.size() / 4
	out.resize(count * 2)
	for i in count:
		out.encode_s16(i * 2, clampi(roundi(samples.decode_float(i * 4) * 32767.0), -32768, 32767))
	return out
