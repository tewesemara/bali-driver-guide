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

  function groupNumber(value, decimal = false) {
    const raw = String(value ?? "").replace(/\./g, "");
    if (!(decimal ? /^\d*(?:,\d*)?$/ : /^\d*$/).test(raw)) return String(value);
    const [whole, fraction] = raw.split(",");
    const grouped = whole.replace(/^0+(?=\d)/, "").replace(/\B(?=(\d{3})+(?!\d))/g, ".");
    return fraction === undefined ? grouped : (grouped || "0") + "," + fraction;
  }

  function numberValue(input) {
    const raw = input.value.replace(/\./g, "").replace(",", ".");
    return /^\d+(?:\.\d+)?$/.test(raw) ? Number(raw) : NaN;
  }

  function groupNumberInput(input, decimal = false) {
    const validator = document.createElement("input");
    validator.type = "number";
    for (const attribute of ["min", "max", "step"]) {
      if (input.hasAttribute(attribute)) validator.setAttribute(attribute, input.getAttribute(attribute));
    }
    const initial = input.value;
    input.type = "text";
    input.inputMode = decimal ? "decimal" : "numeric";

    const validate = () => {
      validator.value = String(numberValue(input));
      input.setCustomValidity(input.value !== "" && (!validator.value || !validator.validity.valid)
        ? "Masukkan angka yang valid sesuai batas kolom." : "");
    };
    const set = value => {
      const formatted = decimal ? String(value ?? "").replace(".", ",") : String(value ?? "");
      input.value = groupNumber(formatted, decimal);
      validate();
    };
    input.addEventListener("input", event => {
      const previous = input.value;
      const remaining = previous.slice(input.selectionStart ?? previous.length).replace(/\./g, "").length;
      input.value = groupNumber(previous, decimal);
      let caret = input.value.length;
      let seen = 0;
      while (caret > 0 && seen < remaining) {
        if (input.value[--caret] !== ".") seen++;
      }
      if (event.inputType === "deleteContentBackward" && input.value[caret - 1] === ".") caret--;
      input.setSelectionRange(caret, caret);
      validate();
    });
    input.form?.addEventListener("reset", () => queueMicrotask(validate));
    set(initial);
    return set;
  }

  return {format, normalizeWhatsApp, groupNumber, groupNumberInput, numberValue, field: (key, value) => format(value, byField.get(key)),
    mark: (input, key) => {
      if (input.tagName === "INPUT" && byField.has(key)) input.dataset.bdgFormat = byField.get(key);
    }};
})();
