"use strict";

const bdgFormat = (() => {
  const exceptions = new Map(
    ["PT", "CV", "BDG", "BYD", "RT", "RW", "BMW", "SIM", "KTP", "SUV", "X5", "iPhone", "iPad", "McDonald's"]
      .map(value => [value.toLowerCase(), value])
  );
  const byField = new Map(Object.entries({
    name: "title", full_name: "title", contact_name: "title", address: "title",
    kabupaten: "title", vehicle_type: "title", guest_origin: "title",
    accommodation: "title", plate_no: "plate", email: "lower", phone: "phone",
    whatsapp: "phone"
  }));

  function normalizeWhatsApp(value) {
    let phone = String(value ?? "").replace(/[\s-]/gu, "");
    if (phone.startsWith("+62")) phone = phone.slice(1);
    else if (phone.startsWith("08")) phone = "62" + phone.slice(1);
    return /^628[1-9][0-9]{7,10}$/.test(phone) ? phone : "";
  }

  function title(value) {
    return value.toLowerCase().split(" ").map(word => {
      const apostrophe = word.includes("’") ? "’" : "'";
      const special = exceptions.get(word.replace(/’/gu, "'"));
      if (special) return special.replace(/'/gu, apostrophe);
      return word.replace(/[^\p{P}]+/gu, part => {
        const [first] = part;
        const [initial, ...rest] = first.toUpperCase();
        return exceptions.get(part) ?? initial + rest.join("").toLowerCase() + part.slice(first.length);
      });
    }).join(" ").replace(/(?<![\p{L}\p{N}_])Uc Silver(?![\p{L}\p{N}_])/gu, "UC SILVER");
  }

  function format(value, kind) {
    if (value == null || !kind) return value;
    const clean = String(value).replace(/\s+/gu, " ").trim();
    if (kind === "phone") return normalizeWhatsApp(clean) || clean;
    if (kind === "upper") return clean.toUpperCase();
    if (kind === "plate") {
      return clean.toUpperCase().replace(/(?<=\p{L})(?=[0-9])|(?<=[0-9])(?=\p{L})/gu, " ");
    }
    if (kind === "lower") return clean.toLowerCase();
    return title(clean);
  }

  return {format, normalizeWhatsApp, field: (key, value) => format(value, byField.get(key)),
    mark: (input, key) => {
      if (input.tagName === "INPUT" && byField.has(key)) input.dataset.bdgFormat = byField.get(key);
    }};
})();
