const subscriptionFields = "id,order_id,driver_id,plan_name,months,amount,method,status,created_at,paid_at,midtrans_id";
const subscriptionColumns = ["Driver", "Order ID", "Referensi Midtrans", "Paket", "Periode", "Jumlah (Rp)", "Metode", "Status", "Tanggal transaksi", "Tanggal bayar", "Masa aktif"];
const subscriptionLabels = {
  creating: "Menyiapkan", checkout_failed: "Checkout gagal", pending: "Menunggu",
  paid: "Berhasil", cancel: "Dibatalkan", expire: "Kedaluwarsa", failure: "Gagal",
  deny: "Ditolak", refund: "Dikembalikan", partial_refund: "Dikembalikan sebagian", challenge: "Dalam peninjauan"
};

function subscriptionDate(value) {
  return value ? new Intl.DateTimeFormat("id-ID", {
    timeZone: "Asia/Makassar", dateStyle: "medium", timeStyle: "short"
  }).format(new Date(value)) + " WITA" : "—";
}

function subscriptionRows(payments, names, periods) {
  const periodByPayment = new Map(periods.map(row => [row.payment_id, row]));
  return payments.map(row => {
    const period = periodByPayment.get(row.id);
    const term = period ? [
      subscriptionDate(period.starts_at), subscriptionDate(period.ends_at)
    ].join(" – ") + (period.revoked_at ? " (dicabut)" : "") : "—";
    return [names.get(row.driver_id) ?? "—", row.order_id, row.midtrans_id ?? "—", row.plan_name, row.months,
      row.amount, row.method ?? "—", subscriptionLabels[row.status] ?? row.status,
      subscriptionDate(row.created_at), subscriptionDate(row.paid_at), term];
  });
}

function subscriptionExport(title, columns, rows, filename, current, status) {
  const actions = operationNode("div");
  actions.className = "actions";
  actions.append(operationButton("Ekspor Excel", () => {
    if (!current()) return;
    if (typeof XLSX === "undefined") {
      status.textContent = "Pustaka Excel gagal dimuat.";
      return;
    }
    const workbook = XLSX.utils.book_new();
    XLSX.utils.book_append_sheet(workbook, XLSX.utils.aoa_to_sheet([columns, ...rows]), "Laporan");
    XLSX.writeFile(workbook, filename + ".xlsx");
  }), operationButton("Simpan sebagai PDF", () => {
    if (!current()) return;
    const page = window.open("", "_blank");
    if (!page) {
      status.textContent = "Izinkan jendela cetak untuk menyimpan PDF.";
      return;
    }
    page.opener = null;
    page.document.title = title;
    const style = page.document.createElement("style");
    style.textContent = "body{font:12px system-ui}table{width:100%;border-collapse:collapse}th,td{border:1px solid #aaa;padding:5px}tr{break-inside:avoid}@page{size:landscape}";
    page.document.head.append(style);
    page.document.body.append(operationNode("h1", title), operationTable(columns, rows));
    page.focus();
    page.print();
  }));
  return actions;
}

function confirmSubscription(plan) {
  return new Promise(resolve => {
    const dialog = operationNode("dialog");
    dialog.className = "driver-detail-modal";
    const form = operationNode("form");
    form.method = "dialog";
    const cancel = operationNode("button", "Batal");
    cancel.value = "cancel";
    const pay = operationNode("button", "Bayar Sekarang");
    pay.className = "primary";
    pay.value = "pay";
    const actions = operationNode("div");
    actions.className = "actions";
    actions.append(cancel, pay);
    form.append(operationNode("h3", "Ringkasan pembayaran Sandbox"),
      operationNode("p", plan.name + " · " + plan.months + " bulan · " + formatRupiah(plan.sale_price)),
      operationNode("p", "Pembayaran satu kali melalui simulator Midtrans."), actions);
    dialog.append(form);
    dialog.addEventListener("close", () => {
      resolve(dialog.returnValue === "pay");
      dialog.remove();
    }, { once: true });
    document.body.append(dialog);
    dialog.showModal();
  });
}

function createDriverSubscriptions() {
  const requestIds = new Map();
  return operationPanel("driverSubscriptions", "Keanggotaan Driver", async (_reload, current, status) => {
    const access = await db.rpc("subscription_access");
    if (access.error) throw access.error;
    const { tester, production_until, sandbox_until } = access.data;
    const environment = tester ? "sandbox" : "production";
    const [plans, periods, payments, driver] = await Promise.all([
      db.from("subscription_plans").select("id,name,months,regular_price,sale_price,description")
        .eq("active", true).in("months", [1, 6, 12]).order("months"),
      operationPages(() => db.from("driver_subscriptions").select("payment_id,starts_at,ends_at,revoked_at")
        .eq("environment", environment).order("starts_at").order("id")),
      operationPages(() => db.from("subscription_payments").select(subscriptionFields)
        .eq("environment", environment).order("created_at", { ascending: false }).order("id")),
      fetchOwnDriverProfile()
    ]);
    if (plans.error || driver.error) throw plans.error ?? driver.error;
    const root = operationNode("div");
    root.append(operationNode("p", driver.data?.name ?? "Driver"),
      operationNode("p", "Status akun: " + (driver.data?.status ?? "—")));
    const renderMembership = (until, label) => {
      root.append(operationNode("h4", label + (until ? "Premium" : "Gratis")));
      if (!until) return;
      const now = Date.now();
      const latest = periods.find(row => !row.revoked_at &&
        Date.parse(row.starts_at) <= now && Date.parse(row.ends_at) > now);
      const payment = payments.find(row => row.id === latest?.payment_id);
      const days = Math.max(0, Math.ceil((Date.parse(until) - Date.now()) / 86400000));
      root.append(operationNode("p", [
        payment?.plan_name ?? "Premium", "Mulai " + subscriptionDate(latest?.starts_at),
        "Berakhir " + subscriptionDate(until), "Sisa " + days + " hari"
      ].join(" · ")));
      if ([7, 3, 1].includes(days)) root.append(operationNode("p", "Masa aktif berakhir dalam " + days + " hari."));
    };
    renderMembership(production_until, "Akun ");
    if (tester) renderMembership(sandbox_until, "Pengujian Sandbox · ");
    root.append(operationNode("p", "Premium mencakup detail dan riwayat transaksi, laporan pendapatan, serta ekspor PDF dan Excel."));
    const monthlyPrice = plans.data.find(plan => plan.months === 1)?.sale_price;
    const cards = operationNode("div");
    cards.className = "grid subscription-plans";
    let busy = false;
    for (const plan of plans.data) {
      const card = operationNode("article");
      card.className = "card";
      card.append(operationNode("h4", plan.name),
        operationNode("p", formatRupiah(plan.sale_price) + " / " + plan.months + " bulan"));
      const monthlyTotal = monthlyPrice * plan.months;
      if (monthlyTotal > plan.sale_price) {
        const saving = (1 - plan.sale_price / monthlyTotal) * 100;
        card.append(operationNode("p", "Hemat " + saving.toLocaleString("id-ID", { maximumFractionDigits: 1 }) + "%"));
      }
      if (plan.months === 12) card.append(operationNode("strong", "Paling Hemat"));
      if (plan.description) card.append(operationNode("p", plan.description));
      if (tester) card.append(operationButton(sandbox_until ? "Perpanjang Langganan" : "Pilih Paket", async () => {
        if (busy || !current()) return;
        busy = true;
        const buttons = [...cards.querySelectorAll("button")];
        buttons.forEach(button => button.disabled = true);
        try {
          if (!await confirmSubscription(plan) || !current()) return;
          status.textContent = "Membuka checkout Sandbox…";
          if (!requestIds.has(plan.id)) requestIds.set(plan.id, crypto.randomUUID());
          const { data, error } = await db.functions.invoke("subscription-checkout", {
            body: { plan_id: plan.id, request_id: requestIds.get(plan.id) }
          });
          if (!current()) return;
          if (error || !data?.checkout_url) {
            const response = await error?.context?.json?.().catch(() => ({}));
            if (error?.context?.status === 409) requestIds.delete(plan.id);
            throw new Error(response?.error ?? "Checkout belum dapat dibuka.");
          }
          const url = new URL(data.checkout_url);
          if (url.origin !== "https://app.sandbox.midtrans.com") throw new Error("Alamat checkout tidak valid.");
          requestIds.delete(plan.id);
          location.assign(url.href);
        } catch (error) {
          if (current()) status.textContent = error.message;
        } finally {
          busy = false;
          buttons.forEach(button => button.disabled = false);
        }
      }));
      cards.append(card);
    }
    root.append(cards);
    if (!tester) root.append(operationNode("p", "Pembayaran Premium belum tersedia untuk umum."));
    root.append(operationNode("h4", "Riwayat pembayaran " + (tester ? "Sandbox" : "Production")));
    const rows = subscriptionRows(payments, new Map(), periods);
    root.append(rows.length ? operationTable(subscriptionColumns.slice(1), rows.map(row => row.slice(1))) :
      operationNode("p", "Belum ada pembayaran."));
    return root;
  });
}

function subscriptionPlanEditor(plan, reload, current) {
  const form = operationNode("form");
  form.className = "card";
  form.append(operationNode("h4", plan?.name ?? "Tambah paket"));
  const fields = new Map();
  for (const [key, label, type, value] of [
    ["name", "Nama", "text", ""], ["months", "Durasi (bulan)", "number", 1],
    ["regular_price", "Harga normal", "number", 20000], ["sale_price", "Harga jual / promo", "number", 20000],
    ["description", "Deskripsi", "text", ""], ["active", "Paket aktif", "checkbox", true]
  ]) {
    const node = operationNode("input");
    node.type = type;
    if (type === "checkbox") node.checked = plan?.[key] ?? value;
    else {
      node.value = plan?.[key] ?? value;
      node.required = key !== "description";
      if (type === "number") { node.min = "0"; node.step = "1"; }
    }
    const field = operationNode("label", label);
    field.append(node);
    form.append(field);
    fields.set(key, node);
  }
  const submit = operationNode("button", "Simpan paket");
  submit.type = "submit";
  submit.className = "primary";
  const message = operationNode("p");
  message.setAttribute("role", "status");
  form.append(submit, message);
  form.onsubmit = async event => {
    event.preventDefault();
    if (!current() || submit.disabled) return;
    submit.disabled = true;
    try {
      const values = Object.fromEntries([...fields].map(([key, node]) => [key,
        node.type === "checkbox" ? node.checked : node.type === "number" ? node.valueAsNumber : node.value.trim()]));
      const query = db.from("subscription_plans");
      const { error } = await (plan ? query.update(values).eq("id", plan.id) : query.insert(values));
      if (error) throw error;
      if (current()) await reload();
    } catch (error) {
      if (current()) message.textContent = "Paket gagal disimpan. " + error.message;
    } finally {
      submit.disabled = false;
    }
  };
  return form;
}

function createOwnerSubscriptions() {
  const environment = operationNode("select");
  for (const label of ["Sandbox", "Production"]) {
    const option = operationNode("option", label);
    option.value = label.toLowerCase();
    environment.append(option);
  }
  const from = operationNode("input");
  const until = operationNode("input");
  from.type = until.type = "date";
  const search = operationNode("input");
  search.type = "search";
  const paymentStatus = operationNode("select");
  paymentStatus.append(new Option("Semua status", ""));
  for (const [value, label] of Object.entries(subscriptionLabels)) {
    paymentStatus.append(new Option(label, value));
  }
  const panel = operationPanel("ownerSubscriptions", "Langganan Driver", async (reload, current, status) => {
    const scope = environment.value;
    if (from.value && until.value && from.value > until.value) throw new Error("Periode tanggal tidak valid.");
    const [summary, plans, payments, periods, drivers] = await Promise.all([
      db.rpc("subscription_owner_summary", { p_environment: scope }),
      db.from("subscription_plans").select("*").order("months"),
      operationPages(() => {
        let query = db.from("subscription_payments").select(subscriptionFields).eq("environment", scope);
        if (paymentStatus.value) query = query.eq("status", paymentStatus.value);
        if (from.value) query = query.gte("created_at", from.value + "T00:00:00+08:00");
        if (until.value) query = query.lte("created_at", until.value + "T23:59:59.999999+08:00");
        return query.order("created_at", { ascending: false }).order("id");
      }),
      operationPages(() => db.from("driver_subscriptions").select("payment_id,starts_at,ends_at,revoked_at")
        .eq("environment", scope).order("id")),
      operationPages(() => db.from("drivers").select("id,name").order("id"))
    ]);
    if (summary.error || plans.error) throw summary.error ?? plans.error;
    const root = operationNode("div");
    root.append(operationTable(["Ringkasan " + scope, "Jumlah"], [
      ["Driver Gratis", summary.data.free], ["Driver Premium / aktif", summary.data.active],
      ["Kedaluwarsa", summary.data.expired], ["Menunggu", summary.data.pending],
      ["Berhasil", summary.data.paid], ["Gagal", summary.data.failed],
      ["Pendapatan hari ini", formatRupiah(summary.data.today)],
      ["Pendapatan bulan ini", formatRupiah(summary.data.month)],
      ["Pendapatan tahun ini", formatRupiah(summary.data.year)]
    ]));
    const settings = operationNode("details");
    settings.append(operationNode("summary", "Pengaturan paket"));
    const editors = operationNode("div");
    editors.className = "grid";
    editors.append(...plans.data.map(plan => subscriptionPlanEditor(plan, reload, current)),
      subscriptionPlanEditor(null, reload, current));
    settings.append(editors);
    root.append(settings, operationNode("h4", "Riwayat pembayaran " + scope));
    const key = search.value.trim().toLocaleLowerCase("id-ID");
    const names = new Map(drivers.map(driver => [driver.id, driver.name]));
    const rows = subscriptionRows(payments, names, periods).filter(row =>
      row.slice(0, 4).some(value => value.toLocaleLowerCase("id-ID").includes(key)));
    if (rows.length) root.append(subscriptionExport("Pembayaran " + scope, subscriptionColumns, rows,
      "pembayaran-" + scope + "-" + baliDate(), current, status), operationTable(subscriptionColumns, rows));
    else root.append(operationNode("p", "Belum ada transaksi yang cocok."));
    return root;
  });
  for (const [label, field] of [["Lingkungan", environment], ["Status pembayaran", paymentStatus], ["Dari tanggal (WITA)", from],
      ["Sampai tanggal (WITA)", until], ["Cari Driver, referensi, atau paket", search]]) {
    const wrapper = operationNode("label", label);
    wrapper.append(field);
    panel.controls.prepend(wrapper);
    field.onchange = panel.reload;
  }
  return panel;
}
