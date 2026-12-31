class_name Seal
extends RefCounted
## Encrypts and signs small values (AES-128-CBC + HMAC-SHA256). A key is 48 bytes:
## 16 for the cipher, 32 for the signature. `tag` keeps messages of one direction or
## purpose from being accepted as another.


static func new_key() -> PackedByteArray:
	return Crypto.new().generate_random_bytes(48)


static func key_from(text: String) -> PackedByteArray:
	return ("cipher/" + text).sha256_buffer().slice(0, 16) + ("sign/" + text).sha256_buffer()


static func pack(key: PackedByteArray, tag: String, value: Variant) -> PackedByteArray:
	var plain := var_to_bytes(value)
	var pad := 16 - plain.size() % 16
	for i in pad:
		plain.append(pad)
	var c := Crypto.new()
	var iv := c.generate_random_bytes(16)
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_ENCRYPT, key.slice(0, 16), iv)
	var body := iv + aes.update(plain)
	aes.finish()
	return _sign(c, key, tag, body) + body


## Returns null for anything damaged, foreign or forged.
static func unpack(key: PackedByteArray, tag: String, data: PackedByteArray) -> Variant:
	if data.size() < 48 or data.size() % 16 != 0:
		return null
	var c := Crypto.new()
	var body := data.slice(16)
	if not c.constant_time_compare(_sign(c, key, tag, body), data.slice(0, 16)):
		return null
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_DECRYPT, key.slice(0, 16), body.slice(0, 16))
	var plain := aes.update(body.slice(16))
	aes.finish()
	var pad := plain[-1]
	if pad < 1 or pad > 16:
		return null
	return bytes_to_var(plain.slice(0, plain.size() - pad))


static func _sign(c: Crypto, key: PackedByteArray, tag: String, body: PackedByteArray) -> PackedByteArray:
	return c.hmac_digest(HashingContext.HASH_SHA256, key.slice(16), tag.to_utf8_buffer() + body).slice(0, 16)
