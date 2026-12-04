const test = require("node:test");
const assert = require("node:assert/strict");

const { hashPin, isValidPin, verifyPin } = require("./pin_crypto");

test("validates four-digit PINs without losing leading zeros", () => {
  assert.equal(isValidPin("0072"), true);
  assert.equal(isValidPin("123"), false);
  assert.equal(isValidPin("12a4"), false);
});

test("uses the legacy default only when no record exists", async () => {
  assert.equal(await verifyPin("1234", null), true);
  assert.equal(await verifyPin("1234", undefined), false);
  assert.equal(await verifyPin("1234", {}), false);
  assert.equal(await verifyPin("1234", false), false);
  assert.equal(
    await verifyPin("1234", {
      salt: "invalid",
      hash: "invalid",
      version: 1,
    }),
    false,
  );
});

test("stores a salted hash rather than a plaintext PIN", async () => {
  const first = await hashPin("0042");
  const second = await hashPin("0042");
  assert.notEqual(first.salt, second.salt);
  assert.notEqual(first.hash, second.hash);
  assert.equal(first.hash.includes("0042"), false);
  assert.equal(await verifyPin("0042", first), true);
});

test("the newest configured PIN replaces all previous PINs", async () => {
  const firstConfiguredPin = await hashPin("5678");
  assert.equal(await verifyPin("1234", firstConfiguredPin), false);
  assert.equal(await verifyPin("5678", firstConfiguredPin), true);

  const latestPin = await hashPin("9999");
  assert.equal(await verifyPin("1234", latestPin), false);
  assert.equal(await verifyPin("5678", latestPin), false);
  assert.equal(await verifyPin("9999", latestPin), true);
});

test("a serialized PIN record remains verifiable", async () => {
  const storedRecord = JSON.parse(JSON.stringify(await hashPin("9999")));
  assert.equal(await verifyPin("9999", storedRecord), true);
  assert.equal(await verifyPin("9999", storedRecord), true);
});

test("rejects malformed or invalid configured records without using default", async () => {
  const malformedRecords = [
    {},
    { salt: "00", hash: "00", version: 1 },
    { salt: "0".repeat(32), hash: "0".repeat(128), version: 2 },
    { salt: "0".repeat(32), hash: "g".repeat(128), version: 1 },
  ];

  for (const record of malformedRecords) {
    assert.equal(await verifyPin("1234", record), false);
  }
});
