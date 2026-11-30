import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";

const source = readFileSync(new URL("../data-format.js", import.meta.url), "utf8");
const { format, field } = runInNewContext(source + "\nbdgFormat");
const cases = [
  ["title", "i wayan surya", "I Wayan Surya"],
  ["title", "I WAYAN SURYA", "I Wayan Surya"],
  ["title", "i WaYaN sUrYa", "I Wayan Surya"],
  ["title", "  jalan\tRAYA\u00a0ubud ", "Jalan Raya Ubud"],
  ["title", "TOYOTA AVANZA", "Toyota Avanza"],
  ["title", "bmw x5", "BMW X5"],
  ["upper", "dk 1234 ab", "DK 1234 AB"],
  ["upper", "dk 5678 xy", "DK 5678 XY"],
  ["title", "pt bali wisata", "PT Bali Wisata"],
  ["lower", "DRIVER@GMAIL.COM", "driver@gmail.com"],
  ["phone", "0812-3456-7890", "6281234567890"],
  ["phone", "+62 812 3456 7890", "6281234567890"],
  ["title", "élodie-marie o’neill", "Élodie-Marie O’Neill"],
  ["title", "éLODIE", "Élodie"],
  ["title", "mcDonald’s uc silver", "McDonald’s UC SILVER"],
  ["title", "", ""],
  ["title", null, null],
  ["phone", "+61 123456", "+61 123456"]
];

for (const [kind, input, expected] of cases) {
  assert.equal(format(input, kind), expected);
  assert.equal(format(expected, kind), expected);
}
assert.equal(field("license_no", "000123"), "000123");
assert.equal(field("reference_code", " AB-001 "), " AB-001 ");
assert.equal(field("notes", "Catatan\n  BEBAS"), "Catatan\n  BEBAS");
console.log(`${cases.length} contoh format dan idempotensi lulus.`);
