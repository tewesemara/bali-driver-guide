"use strict";

function operationNode(tag, value = "") {
  const node = document.createElement(tag);
  node.textContent = value;
  return node;
}

function operationButton(label, handler) {
  const button = operationNode("button", label);
  button.type = "button";
  button.className = /^(?:ekspor|export)(?:\s+(?:to|ke))?\s+excel\b/i.test(label.trim()) ? "secondary excel-export" : "secondary";
  button.onclick = handler;
  return button;
}

const actionIcons = {
  arrow: "m6 9 6 6 6-6",
  eye: "M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12Z M15 12a3 3 0 1 0-6 0 3 3 0 0 0 6 0",
  pencil: "m15 5 4 4 M4 20l4-.8L21 6l-4-4L4 15v5Z",
  trash: "M3 6h18 M9 6V3h6v3 M5 6l1 15h12l1-15 M10 10v7 M14 10v7",
  check: "M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0Z m-14 0 3 3 5-6",
  cross: "M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0Z m-13-3 6 6 m0-6-6 6",
  power: "M12 2v10 M18 6a8 8 0 1 1-12 0",
  powerOff: "m3 3 18 18 M12 2v5 M18 6a8 8 0 0 1 2 9 M6 6a8 8 0 0 0 11 11",
  history: "M3 12a9 9 0 1 1 3 6 M3 7v5h5 M12 7v5l3 2",
  dashboard: "M3 3h7v11H3z M14 3h7v7h-7z M14 14h7v7h-7z M3 18h7v3H3z",
  mail: "M3 5h18v14H3z m0 2 9 6 9-6",
  wallet: "M3 6h16v13H3z m0 0 13-3 1 3 M14 10h7v5h-7z M17 12.5h.1",
  card: "M3 5h18v14H3z M3 9h18 M6 15h4",
  filePen: "M13 3H5v18h7 M13 3v5h5l-5-5Z m0 14-1 4 4-1 5-5-3-3-5 5Z",
  download: "M12 3v12 m-4-4 4 4 4-4 M4 17v4h16v-4",
  plus: "M12 5v14 M5 12h14",
  copy: "M8 8h12v12H8z M16 4H4v12"
};
const actionIconLabels = [
  [/^detail/i,"eye"], [/^edit/i,"pencil"], [/^hapus/i,"trash"],
  [/^setujui/i,"check"], [/^(tolak|batalkan)/i,"cross"],
  [/^nonaktifkan/i,"powerOff"], [/^aktifkan/i,"power"], [/^riwayat/i,"history"],
  [/^lihat dashboard/i,"dashboard"], [/^kirim ulang/i,"mail"],
  [/^input komisi/i,"wallet"], [/^tidak ada komisi/i,"wallet"],
  [/^catat pembayaran/i,"card"], [/^ajukan koreksi/i,"filePen"],
  [/^ekspor|^export/i,"download"], [/^buat akun/i,"plus"], [/^salin/i,"copy"]
];

function actionIcon(name) {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns,"svg");
  svg.setAttribute("viewBox","0 0 24 24");
  svg.setAttribute("aria-hidden","true");
  svg.setAttribute("focusable","false");
  const path = document.createElementNS(ns,"path");
  path.setAttribute("d",actionIcons[name]);
  svg.append(path);
  return svg;
}

let openActionMenu = null;
let actionMenuFrame = 0;
let actionMenuId = 0;
const actionAnchorObserver = typeof IntersectionObserver === "function"
  ? new IntersectionObserver(entries => {
      if (entries.some(entry => entry.target === openActionMenu?.toggle && !entry.isIntersecting)) closeActionMenu();
    })
  : null;

function closeActionMenu(restoreFocus = false) {
  if (!openActionMenu) return;
  const {toggle,panel} = openActionMenu;
  openActionMenu = null;
  actionAnchorObserver?.disconnect();
  if (panel.hasAttribute("popover")) panel.hidePopover();
  panel.hidden = true;
  toggle.setAttribute("aria-expanded","false");
  if (restoreFocus && toggle.isConnected) toggle.focus({preventScroll:true});
}

function positionActionMenu() {
  const {toggle,panel} = openActionMenu;
  if (!toggle.isConnected || !toggle.getClientRects().length) {
    closeActionMenu();
    return;
  }
  const bounds = toggle.getBoundingClientRect();
  const viewport = window.visualViewport;
  const leftEdge = viewport?.offsetLeft ?? 0;
  const topEdge = viewport?.offsetTop ?? 0;
  const width = viewport?.width ?? document.documentElement.clientWidth;
  const height = viewport?.height ?? document.documentElement.clientHeight;
  const margin = 8;
  const gap = 4;
  const above = bounds.top - topEdge - gap - margin;
  const below = topEdge + height - bounds.bottom - gap - margin;
  panel.style.maxWidth = Math.min(180,Math.max(0,width - 2 * margin)) + "px";
  const openUp = panel.scrollHeight > below && above > below;
  panel.style.maxHeight = Math.max(0,openUp ? above : below) + "px";
  panel.style.left = Math.max(leftEdge + margin,Math.min(bounds.right - panel.offsetWidth,
    leftEdge + width - panel.offsetWidth - margin)) + "px";
  panel.style.top = (openUp ? bounds.top - gap - panel.offsetHeight : bounds.bottom + gap) + "px";
}

function updateActionMenuPosition(event) {
  if (!openActionMenu || actionMenuFrame || (event.target instanceof Node && openActionMenu.panel.contains(event.target))) return;
  actionMenuFrame = requestAnimationFrame(() => {
    actionMenuFrame = 0;
    if (openActionMenu) positionActionMenu();
  });
}

document.addEventListener("pointerdown",event => {
  if (openActionMenu && !openActionMenu.root.contains(event.target)) closeActionMenu();
},true);
document.addEventListener("focusin",event => {
  if (openActionMenu && !openActionMenu.root.contains(event.target)) closeActionMenu();
});
document.addEventListener("keydown",event => {
  if (event.key !== "Escape" || !openActionMenu) return;
  if (!openActionMenu.root.isConnected) {
    closeActionMenu();
    return;
  }
  event.preventDefault();
  event.stopPropagation();
  closeActionMenu(true);
},true);
window.addEventListener("scroll",updateActionMenuPosition,{capture:true,passive:true});
window.addEventListener("resize",updateActionMenuPosition);
window.visualViewport?.addEventListener("resize",updateActionMenuPosition);
window.visualViewport?.addEventListener("scroll",updateActionMenuPosition);

function actionMenu(label, buttons) {
  const root = operationNode("div");
  root.className = "bdg-action-menu";
  const panel = operationNode("div");
  panel.className = "bdg-action-panel";
  panel.id = "bdg-action-panel-" + (++actionMenuId);
  panel.setAttribute("role","group");
  panel.setAttribute("aria-label",label);
  if (typeof panel.showPopover === "function") panel.setAttribute("popover","manual");
  panel.hidden = true;

  const toggle = operationButton("",() => {
    if (openActionMenu?.toggle === toggle) closeActionMenu(true);
    else open();
  });
  toggle.className = "bdg-action-toggle";
  toggle.setAttribute("aria-label",label);
  toggle.setAttribute("aria-expanded","false");
  toggle.setAttribute("aria-controls",panel.id);
  toggle.append(actionIcon("arrow"));

  for (const button of buttons) {
    const text = button.textContent.trim();
    const icon = actionIconLabels.find(([pattern]) => pattern.test(text))?.[1];
    button.type = "button";
    button.classList.add("bdg-action-option");
    button.classList.toggle("danger",button.classList.contains("danger") || /^(hapus|tolak|batalkan|nonaktifkan)/i.test(text));
    if (icon) button.prepend(actionIcon(icon));
    panel.append(button);
  }
  root.append(toggle,panel);

  function availableOptions() {
    return Array.from(panel.querySelectorAll("button:not(:disabled):not([aria-disabled='true']):not([aria-busy='true'])"));
  }
  function open() {
    if (openActionMenu?.toggle === toggle) return;
    closeActionMenu();
    openActionMenu = {root,toggle,panel};
    panel.hidden = false;
    if (panel.hasAttribute("popover")) panel.showPopover();
    toggle.setAttribute("aria-expanded","true");
    positionActionMenu();
    actionAnchorObserver?.observe(toggle);
  }
  toggle.addEventListener("keydown",event => {
    if (!["ArrowDown","ArrowUp"].includes(event.key)) return;
    event.preventDefault();
    open();
    const options = availableOptions();
    options[event.key === "ArrowDown" ? 0 : options.length - 1]?.focus();
  });
  panel.addEventListener("keydown",event => {
    if (!["ArrowDown","ArrowUp","Home","End"].includes(event.key)) return;
    const options = availableOptions();
    if (!options.length) return;
    event.preventDefault();
    const index = options.indexOf(document.activeElement);
    const next = {ArrowDown:(index+1)%options.length,ArrowUp:(index-1+options.length)%options.length,
      Home:0,End:options.length-1}[event.key];
    options[next].focus();
  });
  panel.addEventListener("click",event => {
    const button = event.target.closest("button");
    if (!button) return;
    if (button.disabled || button.getAttribute("aria-disabled") === "true" || button.getAttribute("aria-busy") === "true") {
      event.preventDefault();
      event.stopPropagation();
      return;
    }
    closeActionMenu(true);
  },true);
  return root;
}

function operationTable(columns, rows) {
  const wrapper = operationNode("div");
  wrapper.className = "table-wrap";
  const table = operationNode("table");
  const header = table.createTHead().insertRow();
  for (const name of columns) {
    const column = operationNode("th", name);
    column.scope = "col";
    header.append(column);
  }
  const body = table.createTBody();
  for (const values of rows) {
    const row = body.insertRow();
    for (const value of values) {
      const cell = row.insertCell();
      if (value instanceof Node) cell.append(value);
      else cell.textContent = value ?? "—";
    }
  }
  wrapper.append(table);
  return wrapper;
}

async function operationPages(buildQuery) {
  const records = [];
  const pageSize = 200;
  for (let offset = 0; ; offset += pageSize) {
    const { data, error } = await buildQuery().range(offset, offset + pageSize - 1);
    if (error) throw error;
    records.push(...data);
    if (data.length < pageSize) return records;
  }
}

function operationPanel(id, title, render) {
  const root = document.getElementById(id);
  const controls = operationNode("div");
  const status = operationNode("p");
  status.setAttribute("role", "status");
  const content = operationNode("div");
  content.className = "operational-content";
  let generation = 0;

  function clear() {
    generation++;
    status.textContent = "";
    content.replaceChildren();
  }

  async function reload() {
    clear();
    const request = generation;
    const role = window.currentRole;
    const current = () => request === generation && role === window.currentRole;
    status.textContent = "Memuat…";
    try {
      const result = await render(reload, current, status);
      if (!current()) return;
      content.append(result);
      status.textContent = "";
    } catch (error) {
      if (current()) status.textContent = "Gagal memuat. " + error.message;
    }
  }

  controls.className = "actions";
  controls.append(operationButton("Muat ulang", reload));
  root.append(operationNode("h3", title), controls, status, content);
  return { clear, reload, controls };
}

function createClaimPanel(id, staff) {
  return operationPanel(id, staff ? "Tinjau klaim akun Driver" : "Status akun Driver", async (reload, current, status) => {
    const claims = await operationPages(() => {
      const query = staff ? db.rpc("list_driver_claim_review") : db.from("driver_claims").select("id,status,created_at,notes");
      return query.order("created_at", { ascending: false }).order("id");
    });
    if (!staff) {
      const { data, error } = await db.from("drivers").select("id").limit(1);
      if (error) throw error;
      if (data.length) return operationNode("p", "Akun sudah terhubung dengan data Driver.");
      if (!claims.length) return operationNode("p", "Akun belum terhubung. Hubungi administrasi untuk memeriksa nomor WhatsApp pendaftaran.");
    }
    if (!claims.length) return operationNode("p", "Belum ada pengajuan.");
    const section = operationNode("div");
    if (staff) section.append(operationNode("p", "Verifikasi identitas pemohon dengan menghubungi nomor pada data Driver sebelum menyetujui klaim."));
    const normalizeName = name => (name ?? "").normalize("NFC").trim().replace(/\s+/g, " ").toLocaleLowerCase("id-ID");
    for (const claim of claims) {
      const nameMismatch = staff && normalizeName(claim.driver_name) !== normalizeName(claim.claimant_name);
      const card = operationNode("article");
      card.className = "card";
      const labels = { pending: "Menunggu verifikasi", approved: "Disetujui", rejected: "Ditolak" };
      card.append(operationNode("strong", labels[claim.status] ?? claim.status));
      if (staff) {
        card.append(
          operationNode("p", "Data Driver · " + (bdgFormat.field("name", claim.driver_name) ?? "—") + " · " + (claim.driver_phone ?? "—")),
          operationNode("p", "Pemohon · " + [claim.claimant_name, claim.claimant_email, claim.claimant_phone].filter(Boolean).join(" · "))
        );
      }
      if (nameMismatch && claim.status === "pending") {
        card.append(operationNode("strong", "Nama pemohon berbeda dari data Driver."),
          operationNode("p", "Tahan klaim sampai identitas pemohon dan kepemilikan nomor terverifikasi. Jika nomornya sudah berpindah pemilik, tolak klaim."));
      }
      if (claim.notes) card.append(operationNode("p", claim.notes));
      if (staff && claim.status === "pending") {
        const actions = operationNode("div");
        actions.className = "actions";
        async function decide(accept) {
          if (!current()) return;
          const args = { p_claim_id: claim.id };
          if (accept) {
            const question = nameMismatch
              ? "Nama berbeda. Apakah identitas pemohon sudah diverifikasi sebagai Driver yang tercatat dan kepemilikan nomor sudah dipastikan?"
              : "Identitas Driver sudah diverifikasi. Setujui klaim ini?";
            if (!confirm(question)) return;
          } else {
            const reason = prompt("Alasan penolakan");
            if (!reason?.trim()) return;
            args.p_notes = reason.trim();
          }
          approve.disabled = reject.disabled = true;
          try {
            const { error } = await db.rpc(accept ? "approve_driver_claim" : "reject_driver_claim", args);
            if (error) throw error;
            if (current()) await reload();
          } catch (error) {
            if (current()) status.textContent = error.message;
          } finally {
            approve.disabled = reject.disabled = false;
          }
        }
        const approve = operationButton("Setujui klaim", () => decide(true));
        const reject = operationButton("Tolak klaim", () => decide(false));
        actions.append(approve, reject);
        card.append(actions);
      }
      section.append(card);
    }
    return section;
  });
}

const commissionLabels = {
  undetermined: "Perlu Input Komisi", pending: "Menunggu Persetujuan", approved: "Belum Dibayar",
  paid: "Sudah Dibayar", no_commission: "Tidak Ada Komisi", cancelled: "Dibatalkan"
};



function registrationCommissionStatus(status) {
  if(status==="paid")return {label:"Paid",color:"#168343",path:"M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z M7 12l3 3 7-7"};
  if(status==="pending"||status==="approved")return {label:"Unpaid",color:"#c8102e",path:"M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z M12 6v6l4 2"};
  if(status==="undetermined")return {label:"Pending",color:"#a16207",path:"M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z M12 7v6 M12 17h.01"};
  if(status==="no_commission")return {label:"Tidak Ada Komisi",color:"#64748b",path:"M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z M7 12h10"};
  if(status==="cancelled")return {label:"Dibatalkan",color:"#64748b",path:"M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z M8 8l8 8 M16 8l-8 8"};
  return {label:"Status belum tersedia",color:"#64748b",path:"M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z M12 7v6 M12 17h.01"};
}
function registrationCommissionDisplay(status,amount) {
  const zero=status==="no_commission"||(amount!=null&&Number(amount)===0&&["pending","approved","paid"].includes(status));
  if(zero)status="no_commission";
  const info=registrationCommissionStatus(status),root=operationNode("div");root.className="registration-commission-status";
  root.style.cssText="display:grid;grid-template-columns:minmax(0,1fr) 25px;align-items:center;column-gap:5px;row-gap:2px;width:100%;grid-column:1;grid-row:1";
  if(status==="undetermined"||status==="no_commission"){
    const nominal=operationNode("span",status==="undetermined"?"Pending":"Tidak ada komisi");nominal.style.cssText="grid-column:1;grid-row:1;justify-self:end;text-align:right;white-space:normal;color:"+info.color;root.append(nominal);
  }else if(amount!=null){
    const nominal=operationNode("span",formatRupiah(amount));nominal.style.cssText="grid-column:1;grid-row:1;justify-self:end;text-align:right;white-space:nowrap;font-variant-numeric:tabular-nums";root.append(nominal);
  }
  const detail=operationNode("span",info.label);detail.hidden=true;detail.style.cssText="grid-column:1 / -1;grid-row:2;text-align:right;white-space:normal;font-size:11px;font-weight:600;color:"+info.color;
  const toggle=operationButton("",()=>{detail.hidden=!detail.hidden;toggle.setAttribute("aria-expanded",String(!detail.hidden));});
  toggle.title="Lihat status komisi";toggle.setAttribute("aria-label","Status komisi: "+info.label);toggle.setAttribute("aria-expanded","false");
  toggle.style.cssText="grid-column:2;grid-row:1;justify-self:start;display:inline-flex;align-items:center;justify-content:center;width:25px;min-width:0;height:25px;min-height:0;padding:2px;margin:0;border:0;background:transparent;box-shadow:none;color:"+info.color;
  const ns="http://www.w3.org/2000/svg",svg=document.createElementNS(ns,"svg"),path=document.createElementNS(ns,"path");
  svg.setAttribute("viewBox","0 0 24 24");svg.setAttribute("width","20");svg.setAttribute("height","20");svg.setAttribute("fill","none");svg.setAttribute("stroke","currentColor");svg.setAttribute("stroke-width","2");svg.setAttribute("stroke-linecap","round");svg.setAttribute("stroke-linejoin","round");svg.setAttribute("aria-hidden","true");path.setAttribute("d",info.path);svg.append(path);toggle.append(svg);root.append(toggle,detail);return root;
}

function registrationCommissionMenu(label,buttons,status,amount){
  const root=actionMenu(label,buttons),toggle=root.querySelector(".bdg-action-toggle");
  const zero=status==="no_commission"||(amount!=null&&Number(amount)===0&&["pending","approved","paid"].includes(status));
  const palette=zero?["#e5e7eb","#64748b","#cbd5e1"]:status==="undetermined"?["#fff1db","#a16207","#f3d19b"]:["pending","approved","paid"].includes(status)?["#dcfce7","#15803d","#bbdfc5"]:["#e5e7eb","#64748b","#cbd5e1"];
  if(toggle){toggle.style.backgroundColor=palette[0];toggle.style.color=palette[1];toggle.style.borderColor=palette[2];}
  return root;
}

function registrationBonusPercentage(p) {
  const target=Number(p.target), remaining=Number(p.remaining), paid=Number(p.paid_cycles);
  if(!Number.isFinite(target)||target<=0||!Number.isFinite(remaining))return null;
  return !p.repeatable&&paid>0?100:Math.max(0,Math.min(100,Math.floor(remaining/target*100)));
}
function registrationBonusCell(items) {
  if(!Array.isArray(items)||!items.length)return "—";
  const root=operationNode("div");root.style.cssText="display:grid;gap:6px;min-width:115px";
  for(const p of items){
    const pct=registrationBonusPercentage(p);if(pct===null)continue;
    const done=!p.repeatable&&Number(p.paid_cycles)>0,ready=pct===100&&!done,color=pct===100?"#168343":"#c8102e";
    const row=operationNode("div");row.style.cssText="display:flex;align-items:center;gap:7px";
    const ring=operationNode("span");ring.style.cssText="display:inline-flex;flex:none;align-items:center;justify-content:center;width:40px;height:40px;border-radius:50%;background:conic-gradient("+color+" "+pct+"%, #e5e7eb 0)";
    ring.setAttribute("role","img");ring.setAttribute("aria-label",p.name+" "+pct+" persen");
    const inner=operationNode("span",pct+"%");inner.style.cssText="display:flex;align-items:center;justify-content:center;width:32px;height:32px;border-radius:50%;background:white;color:#263832;font-size:10px;font-weight:700";ring.append(inner);
    const labels=operationNode("div"),name=operationNode("strong",p.name);name.style.cssText="display:block;font-size:12px;overflow-wrap:anywhere;max-width:145px";
    const count=operationNode("small",done?"Sudah diberikan":ready?"Target tercapai":Math.min(Number(p.remaining),Number(p.target))+"/"+p.target+" kunjungan");count.style.cssText="display:block;color:"+(pct===100?"#168343":"#52635a");labels.append(name,count);row.append(ring,labels);root.append(row);
  }
  return root;
}
function registrationAchievementCell(stats) {
  if(!stats)return "—";
  const root=operationNode("div");root.style.cssText="display:flex;align-items:center;gap:10px;min-width:140px";
  const total=operationNode("strong",Number(stats.total_visits).toLocaleString("id-ID"));
  total.style.cssText="font-size:17px;min-width:20px;text-align:center;flex:none";
  total.title=Number(stats.total_visits).toLocaleString("id-ID")+" kunjungan";
  total.setAttribute("aria-label",total.title);
  root.append(total);
  const progress=registrationBonusCell(stats.bonus_progress);
  if(typeof progress==="string"){const label=operationNode("small","Tidak ada bonus aktif");label.style.color="#64748b";root.append(label);}
  else root.append(progress);
  return root;
}
function registrationSortKeys(v,stats,commission) {
  const clock=new Intl.DateTimeFormat("en-GB",{timeZone:"Asia/Makassar",hour:"2-digit",minute:"2-digit",second:"2-digit",hourCycle:"h23"});
  const date= v.created_at?new Date(v.created_at):null;
  return [
    v.visit_date, date&&!isNaN(date.getTime())?clock.format(date):null,
    bdgFormat.field("name",v.driver_name), stats?Number(stats.total_visits):null,
    v.driver_phone,v.reference_code, v.guest_count==null?null:Number(v.guest_count),
    v.shopper_count,v.guest_origin,v.arrival_plate_no, commission?.amount==null?null:Number(commission.amount)
  ];
}
function registrationCompare(a,b,direction) {
  const missing=v=>v==null||v===""||(typeof v==="number"&&!Number.isFinite(v));
  if(missing(a)||missing(b))return missing(a)===missing(b)?0:missing(a)?1:-1;
  const order=typeof a==="number"&&typeof b==="number"?a-b:String(a).localeCompare(String(b),"id",{sensitivity:"base",numeric:true});
  return direction==="desc"?-order:order;
}
function registrationTableSort(table,visits,stats,commissions,state,onChange) {
  const native=table.querySelector("table"),headers=Array.from(native.tHead.rows[0].cells),body=native.tBodies[0];
  native.classList.add("registration-compact-table");headers[1].title="Jam kedatangan (WITA)";headers[5].title="Nomor Referensi";
  const pairs=Array.from(body.rows,(row,i)=>({row,keys:registrationSortKeys(visits[i],stats.get(visits[i].id),commissions.get(visits[i].id)),i}));
  const buttons=headers.map((th,column)=>{
    const label=th.textContent;
    const b=operationButton("▾",()=>{state={column,direction:state.column===column&&state.direction==="asc"?"desc":"asc"};onChange(state);apply();});
    b.style.cssText="display:inline-flex;align-items:center;justify-content:center;vertical-align:middle;width:17px;min-width:0;min-height:0;height:19px;padding:0;margin:0 0 0 3px;line-height:1;font-size:14px;border:0;border-radius:2px;background:transparent;box-shadow:none";
    b.setAttribute("aria-label","Urutkan "+label);th.style.whiteSpace="nowrap";th.append(b);
    return {th,b,label};
  });
  function apply(){
    const sorted=[...pairs].sort((a,b)=>registrationCompare(a.keys[state.column],b.keys[state.column],state.direction)||a.i-b.i);
    for(const x of sorted)body.append(x.row);
    buttons.forEach(({th,b,label},i)=>{
      const active=i===state.column,asc=state.direction==="asc";
      b.textContent=active&&asc?"▴":"▾";
      b.style.color=active?"#168343":"inherit";b.style.opacity=active?"1":"0.8";
      b.title="Urutkan "+label+(active&&asc?" menurun":" menaik");
      b.setAttribute("aria-label",b.title);
      th.setAttribute("aria-sort",active?(asc?"ascending":"descending"):"none");
    });
  }
  apply();
}

async function commissionVisitDetails(partnerId, date) {
  const rows = await operationPages(() => {
    const query = db.from("visits").select("id,arrival_plate_no,shopper_count").eq("partner_id", partnerId).order("id");
    return date ? query.eq("visit_date", date) : query;
  });
  return new Map(rows.map(({id, arrival_plate_no, shopper_count}) => [id, {arrival_plate_no, shopper_count}]));
}

function createVisitPanel(id, partner, today = false, undetermined = false, allRegistrations = false) {
  let registrationSortState={column:0,direction:"desc"};
  const title = allRegistrations ? "Seluruh Registrasi Driver" : undetermined ? "Input Komisi Kunjungan" : today ? "Kunjungan hari ini" : "Riwayat kunjungan";
  const date=operationNode("input");date.type="date";date.value=baliDate();
  const visitPeriod=operationNode("select");
  for(const [value,label] of [["today","Hari ini"],["yesterday","Kemarin"],["week","Minggu ini"],["month","Bulan ini"],["year","Tahun ini"],["custom","Pilih tanggal"],["all","Semua waktu"]]){const o=operationNode("option",label);o.value=value;visitPeriod.append(o);}
  visitPeriod.value=today?"today":"all";
  const panel=operationPanel(id, title, async (reload, current, status) => {
    const partnerId = mitraId;
    let visits;
    if (partner) {
      if(undetermined&&!allRegistrations&&!elBDG("mitraCommissionKeyword").value.trim())return operationNode("p","Ketik nama Driver, WhatsApp, plat nomor, atau kode referensi.");
      if (!(undetermined ? mitraOperational : mitraApproved) || !partnerId) return operationNode("p", "Akses belum tersedia.");
      visits = await operationPages(() => {
        let query = db.rpc("partner_visit_rows_with_reference", {p_partner_id: partnerId}).order("created_at", {ascending:false}).order("id");
        if (!undetermined && visitPeriod.value!=="all") {
          const [from,to]=driverActivityRange(visitPeriod.value,baliDate(),date.value,date.value);
          query=query.gte("visit_date",from).lte("visit_date",to);
        }
        if (undetermined && !allRegistrations) query = query.eq("visit_date", commissionFilterDate());
        return query;
      });
    } else {
      visits = await operationPages(() => db.from("visits")
        .select("id,visit_date,created_at,guest_count,guest_origin,accommodation,notes,partners(name),drivers(name)")
        .order("created_at", {ascending:false}).order("id"));
    }
    if (partner && undetermined && visits.length) {
      const details = await commissionVisitDetails(partnerId, allRegistrations ? null : commissionFilterDate());
      if (!current()) return;
      visits = visits.map(visit => ({...visit, ...details.get(visit.id)}));
    }
    const total=visits.length;
    let registrationStats=new Map(),registrationStatsError=false;
    if(allRegistrations&&visits.length){try{const stats=await operationPages(()=>db.rpc("bdg_partner_registration_stats",{p_partner_id:partnerId}).order("visit_id"));registrationStats=new Map(stats.map(row=>[row.visit_id,row]));}catch(e){registrationStatsError=true;}}
    if (partner && undetermined && !allRegistrations) visits=visits.filter(v=>matchesCommissionDriver(v.driver_name,v.driver_phone,v.reference_code,v.visit_date,v.arrival_plate_no));
    let commissionRows=new Map();
    if(partner&&undetermined&&visits.length){const {data,error}=await db.rpc("list_commission_management");if(error)throw error;commissionRows=new Map(data.map(c=>[c.visit_id,c]));}
    const summary=operationNode("div");
    if(partner&&!undetermined){summary.className="visit-summary";for(const [label,value,unit] of [["TOTAL TAMU",visits.reduce((n,v)=>n+Number(v.guest_count||0),0),"Orang"],["TOTAL KEDATANGAN DRIVER",visits.length,"Kunjungan"]]){const card=operationNode("div");card.append(operationNode("strong",label),operationNode("h2",value.toLocaleString("id-ID")),operationNode("span",unit));summary.append(card);}}
    if (!visits.length){const empty=operationNode("div");empty.append(summary,operationNode("p","Belum ada kunjungan yang cocok."));return empty;}
    const columns = [...(partner && !undetermined ? ["No."] : []), "Tanggal", allRegistrations ? "Jam" : "Jam (WITA)", "Driver", ...(allRegistrations ? ["Kunjungan / Pencapaian"] : []), ...(partner ? ["No. WA",allRegistrations ? "No. Ref." : "Kode Referensi"] : []), "Tamu", ...(undetermined ? ["Tamu Belanja"] : []), "Asal", undetermined ? "Plat Nomor" : "Menginap", ...(partner ? [undetermined ? "Komisi" : "Catatan"] : ["Catatan", "Mitra"])];
    const time = new Intl.DateTimeFormat("id-ID", {timeZone:"Asia/Makassar", timeStyle:"short"});
    const table=operationTable(columns, visits.map((v,i) => {
      let commission = commissionLabels[v.commission_status];
      if (partner && undetermined && v.commission_status === "undetermined") {
        commission = operationNode("div");
        commission.append(registrationCommissionDisplay("undetermined",null));
        const controls = operationNode("div");
        controls.className = "actions";
        async function setCommission(noCommission) {
          if (!current()) return;
          const choice = noCommission ? {amount:null,paid:false} : await commissionPaymentDialog();
          if (!choice || !current()) return;
          const {amount,paid}=choice;
          if (!noCommission && (!Number.isSafeInteger(amount) || amount < 0 || amount > 999999999999)) {
            status.textContent = "Masukkan nominal komisi yang valid.";
            return;
          }
          if (input.disabled || none.disabled) return;
          input.disabled = none.disabled = true;
          try {
            const {error} = noCommission
              ? await db.rpc("set_visit_commission", {p_visit_id:v.id,p_amount:null,p_no_commission:true})
              : choice.receipts.length
                ? await db.rpc("set_visit_commission_receipts", {p_visit_id:v.id,p_receipts:choice.receipts,p_paid:paid})
                : await db.rpc("set_visit_commission_payment", {p_visit_id:v.id,p_amount:amount,p_no_commission:false,p_paid:paid});
            if (error) throw error;
            if (current()) {
              if(noCommission){
                commission.replaceChildren(registrationCommissionDisplay("no_commission",null));
                commission.prepend(registrationCommissionMenu("Aksi komisi",[operationButton("Riwayat / Koreksi",()=>openCommissionDriverHistory(v.id,bdgFormat.field("name",v.driver_name)))],"no_commission",null));
              }
              await reload();
              refreshOtherCommissionTable(allRegistrations);
              message("mitraMessage", "Status komisi berhasil diperbarui.", "success");
              
            }
          } catch (error) {
            if (current()) {status.textContent = error.message;message("mitraMessage","Gagal menyimpan komisi: "+error.message,"error");}
          } finally {
            input.disabled = none.disabled = false;
          }
        }
        const input = operationButton("Input Komisi", () => setCommission(false));
        input.className = "primary";
        const none = operationButton("Tidak Ada Komisi", () => setCommission(true));
        controls.append(input, none);
        controls.append(operationButton("Riwayat / Koreksi",()=>openCommissionDriverHistory(v.id,bdgFormat.field("name", v.driver_name))));
        commission.classList.add("commission-cell");commission.prepend(registrationCommissionMenu("Aksi komisi",Array.from(controls.children),"undetermined",null));
      }
      if(partner&&undetermined&&v.commission_status!=="undetermined"){commission=operationNode("div");const c=commissionRows.get(v.id);commission.append(registrationCommissionDisplay(v.commission_status==="no_commission"?"no_commission":(c?.status||v.commission_status),c?.amount??null));const controls=operationNode("div");controls.className="actions";const action=(label,fn)=>{const b=operationButton(label,async()=>{if(!current()||b.disabled)return;b.disabled=true;try{await fn();if(current()){await reload();if(undetermined)refreshOtherCommissionTable(allRegistrations);}}catch(e){if(current())status.textContent=e.message;}finally{b.disabled=false;}});controls.append(b);};const rpc=async(name,args)=>{const {error}=await db.rpc(name,args);if(error)throw error;};if(c&&mitraOperational){const corrections=c.corrections||[];const settled=corrections.filter(r=>r.status==="approved"&&r.decided_at&&Date.parse(r.requested_at)>=Date.parse(c.paid_at)).sort((a,b)=>Date.parse(b.decided_at)-Date.parse(a.decided_at)||b.id.localeCompare(a.id));if(c.status!=="cancelled"&&!corrections.some(r=>r.status==="pending"))action(c.status==="paid"?"Ajukan Koreksi":"Edit Komisi",async()=>{await editCommissionWithReceipts(c.id,c.status==="paid"?(settled[0]?.new_amount??c.amount):c.amount,c.status==="paid",current);});if(c.status==="pending"||c.status==="approved")action("Catat Pembayaran",async()=>{if(!confirm("Catat komisi sebagai sudah dibayar?"))return;if(c.status==="pending")await rpc("approve_commission",{p_commission_id:c.id});await rpc("pay_commission",{p_commission_id:c.id,p_payment_proof_url:null});});if(corrections.some(r=>r.status==="pending")){commission.append(operationNode("p","Menunggu persetujuan koreksi Driver"));if(!c.linked)commission.append(operationNode("p","Driver belum memiliki akun terhubung. Informasikan agar mendaftar dan login."));}}controls.append(operationButton("Riwayat / Koreksi",()=>openCommissionDriverHistory(v.id,bdgFormat.field("name", v.driver_name))));commission.classList.add("commission-cell");commission.prepend(registrationCommissionMenu("Aksi komisi",Array.from(controls.children),v.commission_status==="no_commission"?"no_commission":(c?.status||v.commission_status),c?.amount??null));}
      return [...(partner && !undetermined ? [i+1] : []), v.visit_date, v.created_at ? time.format(new Date(v.created_at)) : null,
        bdgFormat.field("name", partner ? v.driver_name : v.drivers?.name), ...(allRegistrations ? [registrationAchievementCell(registrationStats.get(v.id))] : []), ...(partner ? [v.driver_phone,v.reference_code] : []), v.guest_count, ...(undetermined ? [v.shopper_count ?? "—"] : []), v.guest_origin,
        undetermined ? (v.arrival_plate_no || "—") : v.accommodation, ...(partner ? [undetermined ? commission : v.notes] : [v.notes, v.partners?.name])];
    }));
    if(allRegistrations){registrationTableSort(table,visits,registrationStats,commissionRows,registrationSortState,state=>registrationSortState=state);const section=operationNode("div");section.append(operationNode("p",`Menampilkan ${visits.length} dari ${total} kunjungan`),operationNode("p","Angka di samping lingkaran adalah total kunjungan Driver di Mitra ini. Lingkaran menunjukkan pencapaian setiap program bonus aktif. Urutkan setiap kolom dengan menekan panah pada judulnya."));if(registrationStatsError)section.append(operationNode("p","Data pencapaian bonus dan jumlah kunjungan belum dapat dimuat. Silakan muat ulang."));section.append(table);return section;}if(partner&&undetermined){const section=operationNode("div");section.append(operationNode("p",`Menampilkan ${visits.length} dari ${total} kunjungan`),table);return section;}if(partner&&!undetermined){const section=operationNode("div");section.append(summary,table);return section;}return table;
  });
  if(partner&&!undetermined){
    const label=operationNode("label","Rentang waktu kunjungan");label.append(visitPeriod);
    const dateLabel=operationNode("label","Tanggal kunjungan");dateLabel.append(date);dateLabel.classList.add("hidden");
    panel.controls.classList.add("visit-period-controls");panel.controls.prepend(label,dateLabel);
    visitPeriod.onchange=()=>{dateLabel.classList.toggle("hidden",visitPeriod.value!=="custom");panel.reload();};
    date.onchange=()=>{if(!date.value)date.value=baliDate();panel.reload();};
  }
  return panel;
}

function openArchiveCommissionDeletion(payment, reload, current) {
  if (!current() || window.currentRole !== "owner" || !payment.owner_delete_id ||
      document.getElementById("archiveCommissionDeletion")) return;
  const dialog = operationNode("dialog");
  dialog.id = "archiveCommissionDeletion";
  dialog.className = "driver-detail-modal";
  dialog.setAttribute("aria-label", "Hapus data komisi permanen");
  const form = operationNode("form");
  const status = operationNode("p");
  status.setAttribute("role", "status");
  const label = operationNode("label", "Ketik HAPUS untuk mengonfirmasi");
  const confirmation = operationNode("input");
  confirmation.autocomplete = "off";
  confirmation.required = true;
  label.append(confirmation);
  const cancel = operationButton("Batal", () => dialog.close());
  const submit = operationNode("button", "Hapus Data Permanen");
  submit.type = "submit";
  submit.className = "danger";
  submit.disabled = true;
  const actions = operationNode("div");
  actions.className = "actions";
  actions.append(cancel, submit);
  form.append(label, actions, status);
  dialog.append(operationNode("h3", "Hapus Data Permanen"),
    operationNode("p", [payment.date, payment.partner, payment.driver, formatRupiah(payment.amount)].join(" · ")),
    operationNode("p", "Catatan pembayaran ini, rincian nota, dan koreksi terkait akan dihapus permanen. Kunjungan tetap tercatat. Total laporan akan dihitung ulang."), form);

  let busy = false;
  confirmation.oninput = () => {
    submit.disabled = busy || confirmation.value !== "HAPUS";
  };
  dialog.oncancel = event => { if (busy) event.preventDefault(); };
  dialog.onclose = () => dialog.remove();
  form.onsubmit = async event => {
    event.preventDefault();
    if (busy || !current() || window.currentRole !== "owner" || confirmation.value !== "HAPUS") return;
    busy = submit.disabled = cancel.disabled = true;
    status.textContent = "Sedang menghapus…";
    try {
      const {error} = await db.rpc("delete_archived_commission", {
        p_id:payment.owner_delete_id, p_confirmation:confirmation.value
      });
      if (error) throw error;
      dialog.close();
      if (current()) await Promise.all([reload(), loadDashboardStats()]);
    } catch (error) {
      if (dialog.open) status.textContent = error.message || "Penghapusan gagal.";
    } finally {
      busy = cancel.disabled = false;
      submit.disabled = confirmation.value !== "HAPUS";
    }
  };
  document.body.append(dialog);
  dialog.showModal();
}

function createReportPanel(id, partner) {
  const periods = { day: "Harian", month: "Bulanan", year: "Tahunan" };
  const period = operationNode("select");
  for (const [value, label] of Object.entries(periods)) {
    const option = operationNode("option", label);
    option.value = value;
    period.append(option);
  }
  period.value = "month";
  const year = operationNode("input");
  year.type = "number";
  year.min = "1900";
  year.max = "9998";
  year.required = true;
  year.value = new Intl.DateTimeFormat("id", { timeZone: "Asia/Makassar", year: "numeric" }).format(new Date());
  const range = operationNode("select");
  for (const [value, label] of Object.entries({ year: "Tahun pilihan", today: "Hari ini", yesterday: "Kemarin",
    week: "Minggu ini", month: "Bulan ini", currentYear: "Tahun ini", custom: "Rentang tanggal" })) {
    const option = operationNode("option", label);
    option.value = value;
    range.append(option);
  }
  const start = operationNode("input");
  const end = operationNode("input");
  start.type = end.type = "date";
  start.value = end.value = baliDate();
  function dateRange() {
    const today = baliDate();
    const local = new Date(today + "T00:00:00Z");
    const isoOffset = days => new Date(local.getTime() + days * 86400000).toISOString().slice(0, 10);
    switch (range.value) {
      case "today": return [today, today];
      case "yesterday": return [isoOffset(-1), isoOffset(-1)];
      case "week": return [isoOffset(-((local.getUTCDay() + 6) % 7)), today];
      case "month": return [today.slice(0, 7) + "-01", today];
      case "currentYear": return [today.slice(0, 4) + "-01-01", today];
      case "custom": return [start.value, end.value];
      default:
        if (!year.checkValidity()) throw Error("Masukkan tahun yang valid.");
        return [year.value.padStart(4, "0") + "-01-01", year.value.padStart(4, "0") + "-12-31"];
    }
  }
  const panel = operationPanel(id, "Laporan", async (reload, current, status) => {
    if (partner && !mitraId) return operationNode("p", "Laporan tersedia setelah Mitra terdaftar.");
    const [from, to] = dateRange();
    if (!from || !to || from > to) throw Error("Masukkan rentang tanggal yang valid.");
    const { data, error } = await db.rpc("operational_report", {
      p_start: from, p_end: to, p_period: period.value, p_partner_id: partner ? mitraId : null
    });
    if (error) throw error;
    if (!data.series.length && !data.payments.length) return operationNode("p", "Belum ada aktivitas pada periode tersebut.");
    if (partner) {
      if (!Array.isArray(data.visit_details)) throw Error("Backend detail laporan belum tersedia.");
      const columns = ["Tanggal kunjungan","Kode Referensi","Driver","No. WA","Tamu","Komisi (Rp)","Status Pembayaran"];
      const rows = data.visit_details.filter(v=>v.visit_date>=from&&v.visit_date<=to).sort((a,b)=>String(b.visit_date).localeCompare(String(a.visit_date))).map(v=>[v.visit_date,v.reference_code,bdgFormat.field("name", v.driver),v.driver_phone,v.guest_count,v.effective_amount,v.status==="paid"?"Paid":["pending","approved"].includes(v.status)?"Unpaid":v.status==="cancelled"?"Dibatalkan":v.status==="no_commission"?"Tidak Ada Komisi":"Belum Ditentukan"]);
      const section=operationNode("div");
      const exportButton=operationButton("Ekspor Excel",()=>{
        if(!current())return;
        if(typeof XLSX==="undefined"){status.textContent="Pustaka Excel gagal dimuat.";return;}
        const workbook=XLSX.utils.book_new();
        XLSX.utils.book_append_sheet(workbook,XLSX.utils.aoa_to_sheet([columns,...rows]),"Laporan");
        XLSX.writeFile(workbook,"laporan-"+from+"-"+to+".xlsx");
      });
      section.append(exportButton,operationNode("p","Jumlah kunjungan: "+rows.length),operationTable(columns,rows.map(r=>r.map((v,i)=>i===5&&v!=null?formatRupiah(v):v))));
      return section;
    }
    const columns = ["Periode", "Kunjungan", "Tamu", "Perlu Input Komisi", "Tidak ada komisi",
      "Komisi ditentukan (Rp)", "Belum dibayar (Rp)", "Sudah dibayar (Rp)", "Koreksi disetujui (Rp)"];
    const rows = data.series.map(row => [row.period, Number(row.visits), Number(row.guests),
      Number(row.undetermined), Number(row.no_commission), Number(row.commission),
      Number(row.unpaid), Number(row.paid), Number(row.corrections)]);
    const paymentColumns = ["Tanggal bayar (WITA)", "Mitra", "Driver", "Pembayaran asli (Rp)", "Koreksi disetujui (Rp)"];
    const paymentRows = data.payments.map(row => [row.date, row.partner, row.driver, Number(row.amount), Number(row.correction)]);
    const maxVisits = Math.max(1, ...rows.map(row => row[1]));
    const maxCommission = Math.max(1, ...rows.map(row => row[5]));
    function visualValue(label, value, max, text) {
      const cell = operationNode("div", text);
      const bar = operationNode("progress");
      bar.className = "report-bar";
      bar.max = max;
      bar.value = value;
      bar.setAttribute("aria-label", label);
      cell.append(bar);
      return cell;
    }
    const section = operationNode("div");
    const exportButton = operationButton("Ekspor Excel", () => {
      if (!current()) return;
      if (typeof XLSX === "undefined") {
        status.textContent = "Pustaka Excel gagal dimuat. Muat ulang halaman.";
        return;
      }
      const workbook = XLSX.utils.book_new();
      const sheet = XLSX.utils.aoa_to_sheet([columns, ...rows]);
      sheet["!cols"] = columns.map(label => ({ wch: label.length + 4 }));
      XLSX.utils.book_append_sheet(workbook, sheet, "Aktivitas");
      XLSX.utils.book_append_sheet(workbook, XLSX.utils.aoa_to_sheet([paymentColumns, ...paymentRows]), "Pembayaran");
      XLSX.writeFile(workbook, "laporan-" + periods[period.value].toLowerCase() + "-" + from + ".xlsx");
    });
    section.append(exportButton, operationTable(columns, rows.map(([date, visits, guests, unspecified, none, commission, unpaid, paid, corrections]) => [
      date, visualValue("Kunjungan " + date, visits, maxVisits, visits), guests, unspecified, none,
      visualValue("Komisi ditentukan " + date, commission, maxCommission, formatRupiah(commission)),
      formatRupiah(unpaid), formatRupiah(paid), formatRupiah(corrections)
    ])));
    const canDelete = window.currentRole === "owner";
    const tableColumns = canDelete ? [...paymentColumns, "Aksi"] : paymentColumns;
    const tableRows = paymentRows.map(([date, mitra, driver, amount, correction], index) => {
      const cells = [date, mitra, driver, formatRupiah(amount), formatRupiah(correction)];
      if (!canDelete) return cells;
      const payment = data.payments[index];
      if (!payment.owner_delete_id) return [...cells, "—"];
      const button = operationButton("Hapus Data Permanen", () => openArchiveCommissionDeletion(payment, reload, current));
      button.classList.add("danger");
      return [...cells, button];
    });
    section.append(operationNode("h4", "Riwayat pembayaran"), tableRows.length
      ? operationTable(tableColumns, tableRows)
      : operationNode("p", "Belum ada pembayaran pada rentang ini."));
    return section;
  });
  const periodLabel = operationNode("label", "Periode");
  const yearLabel = operationNode("label", "Tahun");
  periodLabel.append(period);
  yearLabel.append(year);
  const rangeLabel = operationNode("label", "Rentang");
  const startLabel = operationNode("label", "Tanggal awal");
  const endLabel = operationNode("label", "Tanggal akhir");
  rangeLabel.append(range);
  startLabel.append(start);
  endLabel.append(end);
  function toggleDates() {
    yearLabel.classList.toggle("hidden", range.value !== "year");
    startLabel.classList.toggle("hidden", range.value !== "custom");
    endLabel.classList.toggle("hidden", range.value !== "custom");
  }
  range.onchange = () => { toggleDates(); panel.reload(); };
  period.onchange = year.onchange = start.onchange = end.onchange = panel.reload;
  toggleDates();
  if(partner){period.value="day";panel.controls.prepend(rangeLabel,yearLabel,startLabel,endLabel);}else panel.controls.prepend(rangeLabel, periodLabel, yearLabel, startLabel, endLabel);
  return panel;
}

function baliDate() {
  const parts = new Intl.DateTimeFormat("en", {
    timeZone: "Asia/Makassar", year: "numeric", month: "2-digit", day: "2-digit"
  }).formatToParts(new Date());
  return ["year", "month", "day"].map(type => parts.find(part => part.type === type).value).join("-");
}

function createMitraSummary(id) {
  return operationPanel(id, "Ringkasan operasional", async () => {
    const partnerId = mitraId;
    const [visits, result] = await Promise.all([
      operationPages(() => db.from("visits").select("id,guest_count,no_commission_at")
        .eq("partner_id", partnerId).eq("visit_date", baliDate()).order("id")),
      db.rpc("list_commission_management")
    ]);
    if (result.error) throw result.error;
    const commissions = result.data;
    const recorded = new Set(commissions.map(item => item.visit_id));
    const cards = operationNode("div");
    cards.className = "stats-grid";
    const total = statuses => commissions.filter(item => statuses.includes(item.status))
      .reduce((sum, item) => sum + Number(item.amount), 0);
    for (const [label, value] of [
      ["Kunjungan hari ini", visits.length],
      ["Tamu hari ini", visits.reduce((sum, row) => sum + Number(row.guest_count), 0)],
      ["Kunjungan hari ini yang perlu input komisi", visits.filter(row => !recorded.has(row.id) && !row.no_commission_at).length],
      ["Komisi belum dibayar", formatRupiah(total(["pending", "approved"]))],
      ["Komisi sudah dibayar", formatRupiah(total(["paid"]))],
      ["Pengajuan koreksi menunggu keputusan", commissions.filter(item =>
        item.corrections?.some(correction => correction.status === "pending")).length]
    ]) {
      const card = operationNode("div");
      const title = operationNode("div", label);
      const amount = operationNode("div", value);
      card.className = "stat-card";
      title.className = "stat-label";
      amount.className = "stat-value";
      card.append(title, amount);
      cards.append(card);
    }
    return cards;
  });
}

function createDriverHistory(id) {
  const period = operationNode("select");
  for (const [value, label] of [["today","Hari ini"],["yesterday","Kemarin"],["week","Minggu ini"],["currentMonth","Bulan ini"],["currentYear","Tahun ini"],["day","Harian"],["month","Bulanan"],["year","Tahunan"],["all","Semua waktu"]]) {
    const option = operationNode("option", label);
    option.value = value;
    period.append(option);
  }
  period.value = "month";
  const date = operationNode("input");
  date.type = "date";
  date.value = baliDate();
  const periodLabel = operationNode("label", "Periode");
  const dateLabel = operationNode("label", "Tanggal acuan (WITA)");
  periodLabel.append(period);
  dateLabel.append(date);

  const panel = operationPanel(id, "Laporan Kunjungan dan Komisi", async () => {
    if (!date.value) date.value = baliDate();
    const mode = period.value;
    let from = date.value, to = date.value;
    if (["today","yesterday","week","currentMonth","currentYear"].includes(mode)) {
      [from,to]=driverActivityRange(({currentMonth:"month",currentYear:"year"})[mode]||mode,baliDate());
    } else if (mode === "month") {
      const [year, month] = date.value.split("-").map(Number);
      const endOfMonth = new Date(0);
      endOfMonth.setUTCFullYear(year, month, 0);
      const lastDay = endOfMonth.getUTCDate();
      from = date.value.slice(0, 7) + "-01";
      to = date.value.slice(0, 7) + "-" + lastDay;
    } else if (mode === "year") {
      const year = date.value.split("-")[0];
      from = year + "-01-01";
      to = year + "-12-31";
    }
    const visits = await operationPages(() => {
      let query = db.rpc("driver_visit_rows");
      if (mode !== "all") query = query.gte("visit_date", from).lte("visit_date", to);
      return query.order("visit_date", {ascending:false}).order("id");
    });

    const commissions = visits.filter(row => row.amount != null);
    const total = statuses => commissions
      .filter(row => statuses.includes(row.commission_status))
      .reduce((sum, row) => sum + Number(row.amount), 0);
    const content = operationNode("div");
    const totals = operationNode("div");
    totals.className = "driver-totals";
    for (const [label, value] of [
      ["Kunjungan", visits.length.toLocaleString("id-ID")],
      ["Catatan komisi", commissions.length.toLocaleString("id-ID")],
      ["Komisi belum dibayar", formatRupiah(total(["pending", "approved"]))],
      ["Komisi dibayar", formatRupiah(total(["paid"]))]
    ]) {
      const metric = operationNode("div");
      metric.className = "driver-total";
      metric.append(operationNode("span", label), operationNode("strong", value));
      totals.append(metric);
    }
    content.append(totals, visits.length ?
      operationTable(["Tanggal", "Objek wisata", "Tamu", "Nominal", "Status"],
        visits.map(row => [row.visit_date, row.partner_name, row.guest_count,
          row.amount == null ? "—" : formatRupiah(row.amount), commissionLabels[row.commission_status] ?? row.commission_status])) :
      operationNode("p", "Belum ada kunjungan pada periode ini."));
    return content;
  });

  panel.controls.classList.add("driver-period");
  panel.controls.prepend(periodLabel, dateLabel);
  period.onchange = () => {
    dateLabel.classList.toggle("hidden", !["day","month","year"].includes(period.value));
    panel.reload();
  };
  date.onchange = panel.reload;
  return panel;
}

function commissionReceiptAmount(spend, rate) {
  const basisPoints = Math.round(rate * 100);
  return Number((BigInt(spend) * BigInt(basisPoints) + 5000n) / 10000n);
}

function commissionReceiptFields(amount, initial = [], explicitMode = false) {
  const section = operationNode("fieldset");
  section.className = "commission-receipts";
  const rows = operationNode("div");
  const mode = operationNode("p");
  mode.setAttribute("role", "status");
  const defaultRate = receiptRateInput();
  const defaultLabel = operationNode("label", "Persentase komisi untuk semua nota (%)");
  defaultLabel.append(defaultRate);
  const entries = [];
  let lastAutomatic = false;
  const add = operationButton("+ Tambah Nota", () => append().focus());
  const manual = operationButton("Gunakan Komisi Manual", () => {
    if (!confirm("Beralih ke komisi manual? Rincian nota akan dikosongkan dari formulir ini.")) return;
    clear();
    amount.focus();
  });
  const hasDetails = () => defaultRate.value !== "" || defaultRate.validity.badInput ||
    entries.some(({spend, rate, reference}) => spend.value !== "" || rate.value !== "" ||
      spend.validity.badInput || rate.validity.badInput || reference.value.trim());

  function clear() {
    defaultRate.value = "";
    rows.replaceChildren();
    entries.length = 0;
    append();
  }

  function update() {
    let total = 0;
    let totalSpend = 0;
    let incomplete = false;
    const receipts = [];
    entries.forEach(({spend, rate, reference, subtotal, remove}, index) => {
      remove.setAttribute("aria-label", "Hapus nota " + (index + 1));
      const used = spend.value !== "" || spend.validity.badInput || rate.value !== "" ||
        rate.validity.badInput || !!reference.value.trim();
      const effectiveRate = rate.value !== "" || rate.validity.badInput ? rate : defaultRate;
      spend.required = used;
      rate.required = used && defaultRate.value === "";
      const valid = used && spend.value !== "" && effectiveRate.value !== "" &&
        spend.validity.valid && effectiveRate.validity.valid;
      incomplete ||= used && !valid;
      const spendValue = bdgFormat.numberValue(spend);
      const rateValue = effectiveRate.valueAsNumber;
      const commission = valid ? commissionReceiptAmount(spendValue, rateValue) : null;
      subtotal.textContent = valid ? formatRupiah(commission) : "—";
      if (valid) {
        total += commission;
        totalSpend += spendValue;
        const detail = {spend:spendValue, rate:rateValue};
        if (reference.value.trim()) detail.reference = reference.value.trim();
        receipts.push(detail);
      }
    });
    const automatic = explicitMode ? !section.disabled :
      entries.some(({spend}) => spend.value !== "" || spend.validity.badInput);
    amount.readOnly = automatic;
    if (automatic) {
      amount.setCustomValidity("");
      amount.value = incomplete || !receipts.length ? "" : bdgFormat.groupNumber(total);
    }
    else if (lastAutomatic) amount.value = "";
    lastAutomatic = automatic;
    manual.hidden = explicitMode || !automatic;
    add.disabled = entries.length >= 100;
    mode.textContent = automatic
      ? "Total belanja " + formatRupiah(totalSpend) + " · Total komisi " + formatRupiah(total)
      : "Isi Jumlah Komisi secara manual jika belanja kosong.";
    return {automatic, receipts, amount:total, incomplete};
  }

  function append(receipt = {}) {
    const row = operationNode("div");
    row.className = "commission-receipt-row";
    const spend = operationNode("input");
    spend.type = "number";
    spend.min = "0";
    spend.max = "999999999999";
    spend.step = "1";
    spend.inputMode = "numeric";
    bdgFormat.groupNumberInput(spend)(receipt.spend);
    const rate = receiptRateInput();
    rate.className = "commission-receipt-rate";
    rate.title = "Kosongkan untuk memakai tarif umum";
    rate.value = receipt.rate ?? "";
    const reference = operationNode("input");
    reference.maxLength = 100;
    reference.className = "commission-receipt-reference";
    reference.value = receipt.reference ?? "";
    const resizeReference = () => {
      row.style.setProperty("--receipt-digits", Math.max(3, Math.min(12, reference.value.length)) + "ch");
    };
    reference.oninput = resizeReference;
    resizeReference();
    const referenceLabel = operationNode("label", "No. nota");
    reference.setAttribute("aria-label", "Nomor nota (opsional)");
    referenceLabel.append(reference);
    const spendLabel = operationNode("label", "Jumlah Belanja (Rp)");
    const rateLabel = operationNode("label", "Komisi (%)");
    rate.setAttribute("aria-label", "Komisi nota (%)");
    const subtotal = operationNode("output");
    subtotal.setAttribute("aria-label", "Komisi nota");
    const entry = {spend, rate, reference, subtotal, remove:null};
    const remove = operationButton("×", () => {
      entries.splice(entries.indexOf(entry), 1);
      row.remove();
      update();
    });
    remove.classList.add("danger", "commission-receipt-remove");
    entry.remove = remove;
    spendLabel.append(spend);
    rateLabel.append(rate);
    row.append(referenceLabel, spendLabel, rateLabel, subtotal, remove);
    rows.append(row);
    entries.push(entry);
    update();
    return spend;
  }

  const actions = operationNode("div");
  actions.className = "actions";
  actions.append(add, manual);
  section.append(operationNode("legend", "Rincian Belanja Tamu"), defaultLabel, rows, actions, mode);
  section.oninput = update;
  (initial.length ? initial : [{}]).forEach(append);
  return {section, update, clear, hasDetails};
}

function receiptRateInput() {
  const rate = operationNode("input");
  rate.type = "number";
  rate.min = "0";
  rate.max = "100";
  rate.step = "0.01";
  rate.inputMode = "decimal";
  return rate;
}

async function readCommissionReceipts(id) {
  const {data, error} = await db.rpc("read_commission_receipts", {p_id:id});
  if (error) throw error;
  return data;
}

async function editCommissionWithReceipts(id, previous, paid, current) {
  const receipts = await readCommissionReceipts(id);
  if (!current()) return;
  const correction = await editCommissionAmount(previous, paid, receipts);
  if (!correction || !current()) return;
  const args = {p_id:id, p_reason:correction.reason};
  const {error} = correction.receipts.length
    ? await db.rpc("request_commission_receipt_correction", {...args,p_receipts:correction.receipts})
    : await db.rpc("request_commission_correction", {...args,p_amount:correction.amount});
  if (error) throw error;
}

function commissionReceiptDetails(id) {
  const details = operationNode("details");
  const content = operationNode("div");
  details.append(operationNode("summary", "Rincian nota komisi"), content);
  details.ontoggle = async () => {
    if (!details.open || content.childElementCount) return;
    content.append(operationNode("p", "Memuat rincian nota…"));
    try {
      const receipts = await readCommissionReceipts(id);
      if (!receipts.length) content.replaceChildren(operationNode("p", "Komisi manual"));
      else content.replaceChildren(operationTable(["Nota", "Belanja", "Komisi (%)", "Komisi"], receipts.map(({spend,rate,reference}, index) =>
        [reference || index + 1, formatRupiah(spend), rate.toLocaleString("id-ID"), formatRupiah(commissionReceiptAmount(spend,rate))])));
    } catch (error) {
      content.textContent = "Gagal memuat rincian: " + error.message;
    }
  };
  return details;
}

function editCommissionAmount(previous, paid, receipts) {
  return new Promise(resolve => {
    const dialog = operationNode("dialog");
    dialog.className = "driver-detail-modal";
    const title = operationNode("h3", paid ? "Ajukan koreksi komisi" : "Edit komisi");
    const form = operationNode("form");
    form.method = "dialog";
    const amount = operationNode("input");
    amount.type = "number";
    amount.min = "0";
    amount.max = "999999999999";
    amount.step = "0.01";
    amount.required = true;
    bdgFormat.groupNumberInput(amount, true)(previous);
    const receiptFields = commissionReceiptFields(amount, receipts);
    const amountLabel = operationNode("label", "Jumlah Komisi (Rp)");
    amountLabel.append(amount);
    const reason = operationNode("textarea");
    reason.required = true;
    reason.maxLength = 500;
    const reasonLabel = operationNode("label", "Alasan perubahan");
    reasonLabel.append(reason);
    const difference = operationNode("p", "Selisih " + formatRupiah(0));
    difference.setAttribute("aria-live", "polite");
    form.oninput = () => {
      difference.textContent = amount.value === "" ? "" : "Selisih " + formatRupiah(bdgFormat.numberValue(amount) - Number(previous));
    };
    reason.oninput = () => reason.setCustomValidity("");
    const save = operationNode("button", "Simpan");
    save.type = "submit";
    save.className = "primary";
    const actions = operationNode("div");
    actions.className = "actions";
    actions.append(save, operationButton("Batal", () => dialog.close()));
    form.append(operationNode("p", "Nominal sebelumnya " + formatRupiah(previous)), receiptFields.section, amountLabel, difference, reasonLabel, actions);
    dialog.append(title, form);
    document.body.append(dialog);
    let result = null;
    form.onsubmit = event => {
      event.preventDefault();
      const selection = receiptFields.update();
      if (selection.automatic && (selection.incomplete || !selection.receipts.length)) {
        difference.textContent = "Lengkapi nominal dan persentase setiap nota.";
        return;
      }
      const next = selection.automatic ? selection.amount : bdgFormat.numberValue(amount);
      if (!Number.isFinite(next) || next < 0 || next > 999999999999) {
        difference.textContent = "Total komisi di luar batas yang diizinkan.";
        return;
      }
      if (next === Number(previous)) {
        difference.textContent = "Masukkan nominal yang berbeda.";
        return;
      }
      if (!reason.value.trim()) {
        reason.setCustomValidity("Alasan perubahan wajib diisi.");
        reason.reportValidity();
        return;
      }
      result = {amount:next, reason:reason.value.trim(), receipts:selection.receipts};
      dialog.close();
    };
    dialog.onclose = () => { dialog.remove(); resolve(result); };
    dialog.showModal();
  });
}

function createDriverIntake() {
  const form = operationNode("form");
  form.className = "card hidden";
  const source = document.getElementById("driverForm").querySelector(".grid");
  const grid = source.cloneNode(true);
  const mapping = {
    name:"nama", phone:"whatsapp", kabupaten:"kabupaten", address:"alamat",
    vehicle_type:"kendaraan", plate_no:"plat", license_no:"sim"
  };
  const fields = {};
  for (const [key, id] of Object.entries(mapping)) {
    const field = grid.querySelector("#" + id);
    field.id = "mitraDriver_" + key;
    field.previousElementSibling.htmlFor = field.id;
    fields[key] = field;
  }
  fields.name.maxLength = 150;
  fields.phone.type = "tel";
  fields.address.maxLength = 300;
  fields.vehicle_type.maxLength = 100;
  fields.plate_no.maxLength = 30;
  fields.license_no.maxLength = 50;
  fields.license_no.nextElementSibling.id = "mitraDriverLicenseHint";
  fields.license_no.setAttribute("aria-describedby", "mitraDriverLicenseHint");
  const consent = operationNode("input");
  consent.type = "checkbox";
  consent.required = true;
  const consentLabel = operationNode("label");
  consentLabel.className = "driver-consent";
  consentLabel.append(consent, operationNode("span", "Driver sudah diberitahu dan menyetujui pendaftaran data."));
  const save = operationNode("button", "Simpan Driver");
  save.type = "submit";
  save.className = "primary";
  const cancel = operationButton("Batal");
  const actions = operationNode("div");
  actions.className = "actions";
  const status = operationNode("p");
  status.setAttribute("role", "status");
  actions.append(save, cancel);
  form.append(operationNode("h3", "Tambah Driver Baru"), grid, consentLabel, actions, status);
  document.getElementById("mitraDriverIntake").append(form);
  return {form, fields, consent, save, cancel, status};
}

function visitActionDialog(title, description, buttonLabel) {
  return new Promise(resolve => {
    const dialog = operationNode("dialog");
    dialog.className = "driver-detail-modal";
    dialog.setAttribute("aria-label", title);
    const form = operationNode("form");
    form.method = "dialog";
    const actions = operationNode("div");
    actions.className = "actions";
    const confirmButton = operationNode("button", buttonLabel);
    confirmButton.type = "submit";
    confirmButton.className = "primary";
    const exit = operationButton("Keluar", () => dialog.close());
    exit.className = "bdg-exit";
    exit.autofocus = true;
    const heading = operationNode("div");
    heading.className = "visit-dialog-heading";
    heading.append(operationNode("h3", title), exit);
    actions.append(confirmButton);
    form.append(operationNode("p", description));
    form.append(actions);
    let result = null;
    form.onsubmit = event => {
      event.preventDefault();
      result = true;
      dialog.close();
    };
    dialog.append(heading, form);
    dialog.onclose = () => { dialog.remove(); resolve(result); };
    document.body.append(dialog);
    dialog.showModal();
  });
}

const profileCorrectionFields = [
  ["name", "Nama Driver", 150],
  ["kabupaten", "Kabupaten", 100],
  ["address", "Alamat", 300],
  ["license_no", "No. SIM/KTP", 50]
];

async function suggestDriverCorrection(driver) {
  if (!mitraApproved || window.currentRole !== "partner_admin") return;
  const partner = mitraId;
  const onVisit = elBDG("visitDialog").open && selectedVisitDriver === driver.driver_id;
  const request = visitRequestId;
  const epoch = searchEpoch;
  const current = () => partner === mitraId && window.currentRole === "partner_admin" &&
    mitraApproved && epoch === searchEpoch &&
    (!onVisit || (request === visitRequestId && elBDG("visitDialog").open));
  const parentStatus = onVisit ? "visitMessage" : "mitraSearchMessage";
  const dialog = operationNode("dialog");
  dialog.className = "driver-detail-modal bdg-profile-correction";
  dialog.setAttribute("aria-label", "Usulkan Koreksi Profil");
  const heading = operationNode("div");
  heading.className = "visit-dialog-heading";
  const exit = operationButton("Keluar", () => dialog.close());
  exit.className = "bdg-exit";
  heading.append(operationNode("h3", "Usulkan Koreksi Profil"), exit);
  const status = operationNode("p", "Memuat profil Driver…");
  status.setAttribute("role", "status");
  dialog.append(heading, status);
  document.body.append(dialog);
  dialog.showModal();

  let busy = false;
  let previewUrl;
  let stopCamera = () => {};
  dialog.oncancel = event => { if (busy) event.preventDefault(); };
  dialog.onclose = () => {
    stopCamera();
    if (previewUrl) URL.revokeObjectURL(previewUrl);
    dialog.remove();
  };

  try {
    const {data: profile, error} = await db.rpc("mitra_driver_detail", {
      p_partner_id: partner, p_driver_id: driver.driver_id
    });
    if (!dialog.open) return;
    if (!current()) { dialog.close(); return; }
    if (error || !profile) throw error || new Error("Profil Driver tidak tersedia.");

    const form = operationNode("form");
    const locked = operationNode("label", "WhatsApp (terkunci)");
    const phone = operationNode("input");
    phone.type = "tel";
    phone.readOnly = true;
    phone.value = profile.phone || "";
    locked.append(phone);
    form.append(operationNode("p", "Centang hanya data yang ingin dikoreksi."), locked);
    const fields = profileCorrectionFields.map(([key, title, limit]) => {
      const section = operationNode("div");
      const choice = operationNode("label");
      choice.className = "bdg-correction-check";
      const selected = operationNode("input");
      selected.type = "checkbox";
      choice.append(selected, operationNode("span", title));
      const replacement = operationNode("label", "Data pengganti");
      replacement.hidden = true;
      const input = operationNode(key === "kabupaten" ? "select" : "input");
      if (key === "kabupaten") {
        input.add(new Option("Pilih kabupaten", ""));
        for (const district of ["Badung","Bangli","Buleleng","Gianyar","Jembrana","Karangasem","Klungkung","Tabanan","Denpasar"]) {
          input.add(new Option(district, district));
        }
      } else {
        input.maxLength = limit;
        bdgFormat.mark(input, key);
      }
      input.required = true;
      input.disabled = true;
      replacement.append(input);
      section.append(choice, operationNode("p", "Data saat ini: " + (profile[key] || "—")), replacement);
      form.append(section);
      return {key, title, selected, replacement, input};
    });
    form.append(operationNode("p",
      "Koreksi Nama Driver atau No. SIM/KTP wajib melampirkan satu foto identitas Driver (KTP atau SIM)."));

    const proof = operationNode("fieldset");
    proof.hidden = true;
    const documentChoices = operationNode("fieldset");
    documentChoices.className = "bdg-document-choices";
    documentChoices.append(operationNode("legend", "Jenis dokumen (wajib)"));
    const documentTypes = ["SIM", "KTP"].map(value => {
      const label = operationNode("label");
      label.className = "bdg-correction-check";
      const input = operationNode("input");
      input.type = "radio";
      input.name = "correction-document-type";
      input.value = value;
      label.append(input, operationNode("span", value));
      documentChoices.append(label);
      return input;
    });
    const selectedDocumentType = () => documentTypes.find(input => input.checked)?.value ?? null;
    const photoStatus = operationNode("p", "Belum ada foto terlampir.");
    photoStatus.setAttribute("aria-live", "polite");
    const preview = operationNode("img");
    preview.alt = "Pratinjau bukti identitas";
    preview.hidden = true;
    const consentLabel = operationNode("label");
    consentLabel.className = "bdg-correction-check";
    const consent = operationNode("input");
    consent.type = "checkbox";
    consentLabel.append(consent, operationNode("span", "Driver menyetujui pengiriman bukti identitas (wajib)."));
    const pick = operationNode("input");
    let photo = null;
    let uploadedPath = null;
    let cameraRequest = 0;
    let cameraOpen = false;
    let cameraReady = false;
    const cameraPanel = operationNode("div");
    cameraPanel.hidden = true;
    const video = operationNode("video");
    video.muted = true;
    video.autoplay = true;
    video.playsInline = true;
    video.setAttribute("aria-label", "Pratinjau kamera");
    const shutter = operationButton("Potret", capturePhoto);
    shutter.className = "primary";
    const cameraActions = operationNode("div");
    cameraActions.className = "actions";
    cameraActions.append(shutter, operationButton("Tutup kamera", () => stopCamera()));
    cameraPanel.append(video, cameraActions);
    const camera = operationButton("Kamera", openCamera);
    const remove = operationButton("Hapus Foto", () => setPhoto(null));
    remove.hidden = true;
    const choose = operationButton("Pilih File", () => pick.click());
    const actions = operationNode("div");
    actions.className = "actions";
    actions.append(camera, choose, remove);

    stopCamera = () => {
      cameraRequest++;
      cameraOpen = cameraReady = false;
      video.srcObject?.getTracks().forEach(track => track.stop());
      video.srcObject = null;
      cameraPanel.hidden = true;
      camera.disabled = choose.disabled = remove.disabled = false;
      status.textContent = "";
      refresh();
    };

    async function openCamera() {
      if (!dialog.open || !current() || !needsProof() || busy || cameraOpen) return;
      if (!navigator.mediaDevices?.getUserMedia) {
        status.textContent = "Kamera tidak tersedia di browser ini. Gunakan Pilih File untuk mengunggah foto.";
        return;
      }
      const request = ++cameraRequest;
      cameraOpen = true;
      cameraPanel.hidden = false;
      camera.disabled = choose.disabled = remove.disabled = shutter.disabled = true;
      status.textContent = "Menunggu izin kamera…";
      refresh();
      try {
        const stream = await navigator.mediaDevices.getUserMedia({
          video: { facingMode: { ideal: "environment" }, width: { ideal: 1600 }, height: { ideal: 1200 } },
          audio: false
        });
        if (request !== cameraRequest || !dialog.open || !current() || !needsProof()) {
          stream.getTracks().forEach(track => track.stop());
          if (request === cameraRequest) stopCamera();
          return;
        }
        video.srcObject = stream;
        await video.play();
        if (request !== cameraRequest) return;
        cameraReady = true;
        shutter.disabled = false;
        status.textContent = "";
        refresh();
      } catch (error) {
        if (request !== cameraRequest) return;
        stopCamera();
        status.textContent = error.name === "NotAllowedError"
          ? "Izin kamera ditolak. Izinkan kamera untuk situs ini atau gunakan Pilih File."
          : "Kamera gagal dibuka. Pastikan kamera tersedia dan sedang tidak digunakan, atau gunakan Pilih File.";
      }
    }

    function capturePhoto() {
      if (!cameraOpen || !dialog.open || !current() || !video.videoWidth || !video.videoHeight) return;
      const request = cameraRequest;
      shutter.disabled = true;
      const canvas = operationNode("canvas");
      const scale = Math.min(1, 1800 / Math.max(video.videoWidth, video.videoHeight));
      canvas.width = Math.round(video.videoWidth * scale);
      canvas.height = Math.round(video.videoHeight * scale);
      canvas.getContext("2d").drawImage(video, 0, 0, canvas.width, canvas.height);
      canvas.toBlob(blob => {
        if (request !== cameraRequest || !dialog.open || !current()) return;
        stopCamera();
        if (!blob?.size || blob.size > 5242880) {
          status.textContent = "Foto kamera gagal disiapkan. Coba lagi atau gunakan Pilih File.";
          return;
        }
        setPhoto(new File([blob], "bukti-identitas.jpg", { type: "image/jpeg" }));
        status.textContent = "";
      }, "image/jpeg", 0.9);
    }

    pick.type = "file";
    pick.accept = "image/jpeg,image/png,.jpg,.jpeg,.png";
    pick.hidden = true;
    pick.onchange = () => {
      const file = pick.files[0];
      pick.value = "";
      if (!file) return;
      if (!["image/jpeg", "image/png"].includes(file.type) || !file.size || file.size > 5242880) {
        status.textContent = "Pilih foto JPG, JPEG, atau PNG dengan ukuran maksimal 5 MB.";
        return;
      }
      setPhoto(file);
      status.textContent = "";
    };
    proof.append(operationNode("legend", "Bukti identitas"),
      operationNode("p", "Pilih jenis dokumen, lampirkan foto lewat Kamera atau Pilih File, lalu centang persetujuan Driver."),
      documentChoices, actions, pick, cameraPanel, photoStatus, preview, consentLabel);
    const reasonLabel = operationNode("label", "Alasan koreksi (opsional)");
    const reason = operationNode("textarea");
    reason.maxLength = 500;
    reasonLabel.append(reason);
    const submit = operationNode("button", "Kirim Usulan");
    submit.type = "submit";
    submit.className = "primary";
    const requirements = operationNode("p");
    requirements.id = "bdg-correction-requirements";
    requirements.setAttribute("aria-live", "polite");
    submit.setAttribute("aria-describedby", requirements.id);
    form.append(proof, reasonLabel, requirements, submit);
    dialog.insertBefore(form, status);

    const selectedFields = () => fields.filter(field => field.selected.checked);
    const needsProof = () => selectedFields().some(({key}) => key === "name" || key === "license_no");
    function setPhoto(file) {
      if (previewUrl) URL.revokeObjectURL(previewUrl);
      photo = file;
      uploadedPath = null;
      previewUrl = file ? URL.createObjectURL(file) : null;
      if (previewUrl) preview.src = previewUrl;
      else preview.removeAttribute("src");
      preview.hidden = remove.hidden = !file;
      choose.textContent = file ? "Ganti Foto" : "Pilih File";
      photoStatus.textContent = file ? "Foto bukti berhasil dilampirkan." : "Belum ada foto terlampir.";
      refresh();
    }
    function refresh() {
      const selected = selectedFields();
      const required = needsProof();
      proof.hidden = !required;
      const missing = [];
      if (!selected.length) {
        missing.push("Centang setidaknya satu kolom yang ingin dikoreksi.");
      } else {
        const empty = selected.filter(({input}) => !input.value.trim());
        if (empty.length) {
          missing.push("Isi data pengganti untuk " + empty.map(({title}) => title).join(", ") + ".");
        } else if (selected.every(({key, input}) => input.value.trim() === (profile[key] ?? ""))) {
          missing.push("Masukkan data pengganti yang berbeda dari data saat ini.");
        }
      }
      if (required) {
        if (!selectedDocumentType()) missing.push("Pilih jenis dokumen SIM atau KTP.");
        if (!photo) missing.push("Potret atau pilih satu foto bukti identitas.");
        if (!consent.checked) missing.push("Centang persetujuan Driver.");
      }
      const guidance = busy ? "Sedang mengirim usulan…" : cameraOpen
        ? (cameraReady ? "Tekan Potret untuk memakai foto dari kamera, atau pilih Tutup kamera." : "Izinkan akses kamera di browser untuk melanjutkan.")
        : missing.join(" ");
      if (requirements.textContent !== guidance) requirements.textContent = guidance;
      requirements.hidden = !guidance;
      submit.disabled = busy || cameraOpen || missing.length > 0;
    }
    for (const {selected, replacement, input} of fields) {
      selected.onchange = () => {
        replacement.hidden = input.disabled = !selected.checked;
        if (cameraOpen && !needsProof()) stopCamera();
        refresh();
      };
      input.oninput = refresh;
      input.onchange = refresh;
    }
    for (const input of documentTypes) input.onchange = refresh;
    consent.onchange = refresh;
    status.textContent = "";
    refresh();

    form.onsubmit = async event => {
      event.preventDefault();
      if (submit.disabled || !current()) return;
      const changes = Object.fromEntries(selectedFields().map(({key, input}) => [key, input.value.trim()]));
      const documentFile = needsProof() ? photo : null;
      const documentType = documentFile ? selectedDocumentType() : null;
      busy = exit.disabled = true;
      form.inert = true;
      refresh();
      status.textContent = "Mengirim usulan…";
      try {
        if (documentFile && !uploadedPath) {
          const {data: {user}, error: authError} = await db.auth.getUser();
          if (authError || !user || !current()) throw authError || new Error("Sesi Mitra sudah berubah.");
          const extension = documentFile.type === "image/png" ? "png" : "jpg";
          const path = user.id + "/" + crypto.randomUUID() + "." + extension;
          const {error: uploadError} = await db.storage.from("bdg-driver-identity").upload(path, documentFile);
          if (uploadError) throw uploadError;
          uploadedPath = path;
        }
        if (!current()) throw new Error("Sesi Mitra sudah berubah.");
        const {error: submitError} = await db.rpc("partner_submit_profile_correction", {
          p_partner_id: partner, p_driver_id: driver.driver_id, p_changes: changes,
          p_reason: reason.value.trim() || null, p_document_type: documentType,
          p_document_path: documentFile ? uploadedPath : null, p_consent: !!documentFile && consent.checked
        });
        if (submitError) throw submitError;
        if (current()) message(parentStatus, "Usulan koreksi dikirim ke administrasi.", "success");
        dialog.close();
      } catch (error) {
        status.textContent = error.message || "Usulan koreksi gagal dikirim.";
      } finally {
        busy = exit.disabled = form.inert = false;
        refresh();
      }
    };
  } catch (error) {
    if (dialog.open) status.textContent = error.message || "Profil Driver gagal dimuat.";
  }
}

let driverProvenanceRequest = 0;
async function loadDriverProvenance(id) {
  const target = document.getElementById("driverProvenance");
  const request = ++driverProvenanceRequest;
  target.textContent = "Memuat sumber penambahan…";
  const query = action => db.from("audit_logs")
    .select("partner_id,actor_id,created_at,new_data")
    .eq("target_table", "drivers").eq("target_id", id).eq("action", action)
    .order("created_at", {ascending:false});
  const [provenance, corrections] = await Promise.all([
    query("partner_add_driver").limit(1),
    query("partner_suggest_driver_correction").limit(50)
  ]);
  if (request !== driverProvenanceRequest || !staffBDG()) return;
  if (provenance.error || corrections.error) {
    target.textContent = "Sumber penambahan atau usulan koreksi gagal dimuat.";
    return;
  }
  const entry = provenance.data[0];
  const format = new Intl.DateTimeFormat("id-ID", {timeZone:"Asia/Makassar",dateStyle:"medium",timeStyle:"short"});
  target.replaceChildren(operationNode("p", entry
    ? "Ditambahkan oleh Admin Mitra " + entry.partner_id + " · Pengguna " + entry.actor_id + " · " + format.format(new Date(entry.created_at)) + " WITA"
    : "Sumber penambahan belum tercatat."));
  const suggestions = corrections.data;
  if (suggestions.length) {
    target.append(operationNode("h3", "Usulan koreksi dari Mitra"));
    for (const row of suggestions) {
      target.append(operationNode("p", row.new_data.notes + " · Mitra " + row.partner_id + " · " + format.format(new Date(row.created_at)) + " WITA"));
    }
  }
}

function driverDate(value) {
  if (!value) return "—";
  return new Intl.DateTimeFormat("id-ID", {timeZone:"Asia/Makassar",dateStyle:"medium",timeStyle:"short"})
    .format(new Date(value)) + " WITA";
}

function refreshDriverCounts() {
  const counts = {"Aktif":0, "Tidak Aktif":0, "Menunggu":0};
  for (const driver of drivers) if (Object.hasOwn(counts, driver.status)) counts[driver.status]++;
  elBDG("total").textContent = drivers.length;
  elBDG("totalDriverActive").textContent = counts.Aktif;
  elBDG("totalDriverInactive").textContent = counts["Tidak Aktif"];
  elBDG("totalDriverPending").textContent = counts.Menunggu;
  staffCountCards(elBDG("driverListCounts"), [
    ["Total Driver", drivers.length], ["Aktif", counts.Aktif],
    ["Tidak Aktif", counts["Tidak Aktif"]], ["Menunggu", counts.Menunggu]
  ]);
}

const driverStatusActions = {
  "Menunggu": {label:"Aktifkan Driver", next:"Aktif", confirm:"Ya, Aktifkan", done:"Driver berhasil diaktifkan."},
  "Aktif": {label:"Nonaktifkan Driver", next:"Tidak Aktif", confirm:"Ya, Nonaktifkan", done:"Driver berhasil dinonaktifkan."},
  "Tidak Aktif": {label:"Aktifkan Kembali", next:"Aktif", confirm:"Ya, Aktifkan", done:"Driver berhasil diaktifkan kembali."}
};
const driverStatusAuditActions = ["activate_driver", "deactivate_driver", "reactivate_driver"];
let statusDetailId = null;
let statusHistoryRequest = 0;
let statusSaving = false;

function updateDriverStatusDetail(driver) {
  const status = elBDG("detailStatus");
  status.textContent = driver.status;
  status.dataset.status = driver.status;
  const action = driverStatusActions[driver.status];
  const button = elBDG("driverStatusAction");
  button.textContent = action?.label || "";
  button.classList.toggle("hidden", window.currentRole !== "owner" || !action);
  elBDG("driverStatusConfirmation").classList.add("hidden");
}

function openDriverStatus(driver) {
  statusDetailId = driver.id;
  elBDG("driverStatusMessage").textContent = "";
  updateDriverStatusDetail(driver);
  loadDriverStatusHistory(driver.id);
}

async function loadDriverStatusHistory(id) {
  const target = elBDG("driverStatusHistory");
  const request = ++statusHistoryRequest;
  target.replaceChildren();
  if (window.currentRole !== "owner") return;
  target.textContent = "Memuat riwayat status…";
  try {
    const rows = await operationPages(() => db.from("audit_logs")
      .select("id,created_at,actor_id,old_data,new_data")
      .eq("target_table","drivers").eq("target_id",id).in("action",driverStatusAuditActions)
      .order("created_at",{ascending:false}).order("id"));
    if (request !== statusHistoryRequest || window.currentRole !== "owner") return;
    target.replaceChildren(operationNode("h3","Riwayat Perubahan Status"));
    if (!rows.length) {
      target.append(operationNode("p","Belum ada perubahan status tercatat."));
      return;
    }
    target.append(operationTable(["Waktu","Pengguna","Status sebelumnya","Status terbaru","Alasan"],
      rows.map(row => [driverDate(row.created_at),row.actor_id,row.old_data.status,row.new_data.status,row.new_data.reason])));
  } catch {
    if (request === statusHistoryRequest && window.currentRole === "owner") target.textContent = "Riwayat status gagal dimuat.";
  }
}

function bindDriverStatusControls() {
  const form = elBDG("driverStatusConfirmation");
  const reason = elBDG("driverStatusReason");
  const submit = elBDG("driverStatusConfirm");
  const cancel = elBDG("driverStatusCancel");
  const actionButton = elBDG("driverStatusAction");
  elBDG("driverStatusFilter").onchange = renderDrivers;
  actionButton.onclick = () => {
    if (window.currentRole !== "owner" || statusSaving) return;
    const driver = drivers.find(item => item.id === statusDetailId);
    const action = driverStatusActions[driver?.status];
    if (!action) return;
    form.reset();
    reason.setCustomValidity("");
    reason.required = action.next === "Tidak Aktif";
    reason.classList.toggle("hidden", !reason.required);
    elBDG("driverStatusReasonLabel").classList.toggle("hidden", !reason.required);
    elBDG("driverStatusQuestion").textContent = action.label + " " + driver.name + "?";
    submit.textContent = action.confirm;
    form.classList.remove("hidden");
    actionButton.classList.add("hidden");
    (reason.required ? reason : submit).focus();
  };
  reason.oninput = () => reason.setCustomValidity("");
  cancel.onclick = () => {
    const driver = drivers.find(item => item.id === statusDetailId);
    if (!statusSaving && driver) updateDriverStatusDetail(driver);
  };
  form.onsubmit = async event => {
    event.preventDefault();
    if (window.currentRole !== "owner" || statusSaving) return;
    const driver = drivers.find(item => item.id === statusDetailId);
    const action = driverStatusActions[driver?.status];
    if (!action) return;
    if (reason.required && !reason.value.trim()) {
      reason.setCustomValidity("Alasan penonaktifan wajib diisi.");
      reason.reportValidity();
      return;
    }
    statusSaving = submit.disabled = cancel.disabled = true;
    message("driverStatusMessage","Menyimpan status…");
    try {
      const {data,error} = await db.rpc("change_driver_status", {
        p_driver_id:driver.id, p_expected_status:driver.status, p_new_status:action.next,
        p_reason:reason.required ? reason.value.trim() : null
      });
      if (window.currentRole !== "owner") return;
      if (error) throw error;
      const updated = drivers.find(item => item.id === driver.id);
      if (updated) updated.status = data;
      refreshDriverCounts();
      renderDrivers();
      message("listMessage",action.done,"success");
      if (statusDetailId === driver.id && updated) {
        updateDriverStatusDetail(updated);
        message("driverStatusMessage",action.done,"success");
        loadDriverStatusHistory(driver.id);
      }
    } catch (error) {
      if (window.currentRole === "owner" && statusDetailId === driver.id) message("driverStatusMessage",error.message,"error");
    } finally {
      statusSaving = submit.disabled = cancel.disabled = false;
    }
  };
}

function staffEditor(id) {
  const dialog = document.getElementById(id);
  const form = dialog.querySelector("form");
  const buttons = dialog.querySelectorAll("button");
  const read = () => JSON.stringify([...form.elements].filter(field => field.matches("input, select, textarea"))
    .map(field => field.value));
  let baseline;
  let saving = false;

  function close(force = false) {
    if (!dialog.open) return true;
    if (!force && (saving || (read() !== baseline && !confirm("Buang perubahan yang belum disimpan?")))) return false;
    dialog.close();
    form.reset();
    return true;
  }

  dialog.addEventListener("cancel", event => {
    event.preventDefault();
    close();
  });
  dialog.querySelectorAll("[data-close-dialog]").forEach(button => {
    button.onclick = () => close();
  });
  return {
    get saving() { return saving; },
    open() {
      baseline = read();
      if (!dialog.open) dialog.showModal();
    },
    close,
    setSaving(value) {
      saving = value;
      for (const button of buttons) button.disabled = value;
      form.setAttribute("aria-busy", String(value));
    }
  };
}

function staffCountCards(target, counts) {
  target.replaceChildren(...counts.map(([label, count]) => {
    const card = operationNode("div");
    card.className = "stat-card";
    const title = operationNode("div", label);
    title.className = "stat-label";
    const value = operationNode("div", count);
    value.className = "stat-value";
    card.append(title, value);
    return card;
  }));
}

function showStaffDataDetail(title, fields) {
  elBDG("staffDataDetailTitle").textContent = title;
  const list = elBDG("staffDataDetailFields");
  list.replaceChildren(...fields.flatMap(([label, value]) => [
    operationNode("dt", label), operationNode("dd", value || "—")
  ]));
  elBDG("staffDataDetail").showModal();
}

function commissionPaymentDialog(){
 return new Promise(resolve=>{
  const dialog=operationNode("dialog");dialog.className="driver-detail-modal";
  const form=operationNode("form");
  const amount=operationNode("input");amount.type="text";amount.inputMode="numeric";amount.required=true;amount.autocomplete="off";amount.placeholder="0";
  amount.min = "0";
  amount.max = "999999999999";
  amount.step = "1";
  bdgFormat.groupNumberInput(amount);
  const receiptFields = commissionReceiptFields(amount, [], true);
  const method = operationNode("select");
  method.add(new Option("Hitung dari Belanja", "receipts"));
  method.add(new Option("Isi Komisi Manual", "manual"));
  const methodLabel = operationNode("label", "Cara input komisi");
  methodLabel.append(method);
  method.onchange = () => {
    if (method.value === "manual" && receiptFields.hasDetails() &&
        !confirm("Beralih ke komisi manual? Rincian belanja akan dikosongkan.")) {
      method.value = "receipts";
      return;
    }
    const manual = method.value === "manual";
    receiptFields.section.hidden = receiptFields.section.disabled = manual;
    if (manual) receiptFields.clear();
    receiptFields.update();
    notice.textContent = "";
    if (manual) amount.focus();
  };
  const label=operationNode("label","Jumlah Komisi (Rp)");label.append(amount);
  const paid=operationNode("button","Bayar (Paid)");paid.type="button";paid.className="primary";
  const unpaid=operationNode("button","Belum Dibayar (Unpaid)");unpaid.type="button";unpaid.className="secondary";
  const actions=operationNode("div");actions.className="actions";actions.append(paid,unpaid);
  let result=null;
  const notice = operationNode("p");
  notice.setAttribute("role", "status");
  function choose(isPaid) {
    if (result) return;
    const selection = receiptFields.update();
    if (!form.reportValidity()) return;
    if (selection.automatic && (selection.incomplete || !selection.receipts.length)) {
      notice.textContent = "Lengkapi nominal dan persentase komisi untuk setidaknya satu nota.";
      return;
    }
    const total = selection.automatic ? selection.amount : bdgFormat.numberValue(amount);
    if (total > 999999999999) { notice.textContent = "Total komisi terlalu besar."; return; }
    result = {amount:total, paid:isPaid, receipts:selection.receipts};
    paid.disabled = unpaid.disabled = true;
    dialog.close();
  }
  paid.onclick=()=>choose(true);unpaid.onclick=()=>choose(false);
  form.onsubmit=e=>e.preventDefault();
  actions.append(operationButton("Batal", () => dialog.close()));
  form.append(methodLabel,receiptFields.section,label,notice,actions);
  dialog.append(operationNode("h3","Input Komisi"),form);
  dialog.addEventListener("close",()=>{dialog.remove();resolve(result);},{once:true});
  dialog.addEventListener("click",e=>{if(e.target===dialog){const r=dialog.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)dialog.close();}});
  document.body.append(dialog);dialog.showModal();
 });
}

async function saveDriverVehicle(driver, changes) {
  const {data, error} = await db.rpc("partner_update_driver_vehicle", {
    p_partner_id: mitraId,
    p_driver_id: driver.driver_id,
    p_expected: Object.fromEntries(Object.keys(changes).map(key => [key, (driver.vehicleSnapshot ?? driver)[key] ?? null])),
    p_changes: changes
  });
  if (error) throw error;
  Object.assign(driver, data);
  driver.vehicleSnapshot = data;
}

function editDriverVehicle(driver, onSaved) {
  if (!mitraApproved || window.currentRole !== "partner_admin") return;
  const partner = mitraId;
  const epoch = searchEpoch;
  const dialog = operationNode("dialog");
  dialog.className = "driver-detail-modal";
  dialog.setAttribute("aria-label", "Edit Kendaraan");
  const form = operationNode("form");
  const fields = {};
  for (const [key, title, limit] of [
    ["vehicle_type", "Jenis kendaraan", 100],
    ["plate_no", "Plat nomor", 30]
  ]) {
    const label = operationNode("label", title);
    const field = operationNode("input");
    field.value = driver[key] || "";
    field.maxLength = limit;
    field.required = true;
    bdgFormat.mark(field, key);
    fields[key] = field;
    label.append(field);
    form.append(label);
  }
  const status = operationNode("p");
  status.setAttribute("role", "status");
  const save = operationNode("button", "Simpan Perubahan Kendaraan");
  save.className = "primary bdg-vehicle-save";
  save.type = "submit";
  const exit = operationButton("Keluar", () => dialog.close());
  exit.className = "bdg-exit";
  const heading = operationNode("div");
  heading.className = "visit-dialog-heading";
  heading.append(operationNode("h3", "Edit Kendaraan"), exit);
  form.append(save, status);
  form.onsubmit = async event => {
    event.preventDefault();
    if (save.disabled || partner !== mitraId || epoch !== searchEpoch ||
        window.currentRole !== "partner_admin" || !mitraApproved) return;
    save.disabled = exit.disabled = true;
    status.textContent = "Menyimpan…";
    try {
      const values = Object.fromEntries(Object.entries(fields).map(
        ([key, field]) => [key, bdgFormat.field(key, field.value)]
      ));
      await saveDriverVehicle(driver, values);
      if (epoch === searchEpoch && partner === mitraId && dialog.open) {
        status.textContent = "Perubahan kendaraan tersimpan.";
        onSaved?.();
      }
    } catch (error) {
      status.textContent = error.message || "Perubahan kendaraan gagal disimpan.";
    } finally {
      save.disabled = exit.disabled = false;
    }
  };
  dialog.oncancel = event => { if (save.disabled) event.preventDefault(); };
  dialog.onclose = () => dialog.remove();
  dialog.append(heading, form);
  document.body.append(dialog);
  dialog.showModal();
}

function chooseArrivalPlate(registered, arrival) {
  return new Promise(resolve => {
    const dialog = operationNode("dialog");
    dialog.className = "driver-detail-modal";
    dialog.setAttribute("aria-label", "Plat kendaraan berbeda");
    const update = operationButton("Perbarui Plat Driver", () => dialog.close("update"));
    update.className = "primary bdg-vehicle-save";
    const current = operationButton("Gunakan untuk Kunjungan Ini Saja", () => dialog.close("visit"));
    current.autofocus = true;
    const actions = operationNode("div");
    actions.className = "actions";
    actions.append(update, current);
    dialog.append(operationNode("h3", "Plat kendaraan berbeda"),
      operationNode("p", "Plat nomor terdaftar: " + (registered || "—")),
      operationNode("p", "Plat nomor saat kedatangan: " + arrival), actions);
    dialog.onclose = () => {
      dialog.remove();
      resolve(dialog.returnValue);
    };
    document.body.append(dialog);
    dialog.showModal();
  });
}

let correctionReviewVersion = 0;
async function loadProfileCorrectionReview() {
  if (!staffBDG()) return;
  const version = ++correctionReviewVersion;
  const status = elBDG("profileCorrectionsStatus");
  const list = elBDG("profileCorrectionsList");
  const filter = elBDG("profileCorrectionsFilter").value;
  const current = () => staffBDG() && version === correctionReviewVersion;
  status.textContent = "Memuat usulan…";
  list.replaceChildren();
  try {
    const [count, entries] = await Promise.all([
      db.from("driver_profile_corrections").select("id", {head:true, count:"exact"}).eq("status", "pending"),
      db.from("driver_profile_correction_review").select("*").eq("status", filter)
        .order("submitted_at", {ascending:false}).limit(100)
    ]);
    if (!current()) return;
    if (count.error || entries.error) throw count.error || entries.error;
    status.textContent = count.count + " usulan menunggu keputusan." +
      (entries.data.length ? "" : " Belum ada usulan pada status ini.");
    for (const row of entries.data) {
      const button = operationButton(row.driver_name || "Driver " + row.driver_id, () => {
        if (current()) openProfileCorrectionReview(row);
      });
      const item = operationNode("li");
      item.append(button, operationNode("p", (row.partner_name || row.partner_id) + " · " + driverDate(row.submitted_at)));
      list.append(item);
    }
  } catch (error) {
    if (current()) status.textContent = error.message || "Daftar usulan gagal dimuat.";
  }
}

function openProfileCorrectionReview(row) {
  const role = window.currentRole;
  const dialog = operationNode("dialog");
  dialog.className = "driver-detail-modal bdg-profile-correction";
  dialog.setAttribute("aria-label", "Tinjau usulan koreksi");
  const current = () => staffBDG() && window.currentRole === role && dialog.open;
  const heading = operationNode("div");
  heading.className = "visit-dialog-heading";
  const exit = operationButton("Keluar", () => dialog.close());
  exit.className = "bdg-exit";
  heading.append(operationNode("h3", row.driver_name || "Tinjau usulan koreksi"), exit);
  const status = operationNode("p");
  status.setAttribute("role", "status");
  const details = operationNode("dl");
  for (const [key, label] of profileCorrectionFields) {
    if (!Object.hasOwn(row.new_values, key)) continue;
    details.append(operationNode("dt", label),
      operationNode("dd", (row.old_values[key] || "—") + " → " + row.new_values[key]));
  }
  dialog.append(heading, operationNode("p", "Mitra " + (row.partner_name || row.partner_id)),
    operationNode("p", driverDate(row.submitted_at)), details);
  if (row.reason) dialog.append(operationNode("p", "Alasan pengajuan: " + row.reason));
  if (row.decided_at) dialog.append(operationNode("p", "Diproses " + driverDate(row.decided_at)));
  if (row.rejection_reason) dialog.append(operationNode("p", "Alasan penolakan: " + row.rejection_reason));
  if (row.document_path) {
    const proof = operationNode("img");
    proof.alt = "Bukti identitas " + row.document_type;
    proof.hidden = true;
    proof.referrerPolicy = "no-referrer";
    const zoom = operationButton("Perbesar foto", () => {
      const enlarged = proof.classList.toggle("bdg-proof-enlarged");
      zoom.textContent = enlarged ? "Perkecil foto" : "Perbesar foto";
    });
    zoom.hidden = true;
    const show = operationButton("Lihat bukti " + row.document_type, async () => {
      if (!current()) return;
      show.disabled = true;
      try {
        const {data, error} = await db.storage.from("bdg-driver-identity").createSignedUrl(row.document_path, 60);
        if (error) throw error;
        if (!current()) return;
        proof.src = data.signedUrl;
        proof.hidden = zoom.hidden = false;
      } catch {
        if (current()) status.textContent = "Bukti identitas gagal dimuat.";
      } finally {
        show.disabled = false;
      }
    });
    dialog.append(show, zoom, proof);
  }
  let submitting = false;
  if (row.status === "pending") {
    const reasonLabel = operationNode("label", "Alasan penolakan");
    const reason = operationNode("textarea");
    reason.maxLength = 500;
    reasonLabel.append(reason);
    const decide = async approve => {
      if (!current() || submitting) return;
      if (!approve && !reason.value.trim()) {
        status.textContent = "Isi alasan penolakan.";
        reason.focus();
        return;
      }
      submitting = accept.disabled = reject.disabled = exit.disabled = true;
      try {
        const {error} = await db.rpc("decide_driver_profile_correction", {
          p_id:row.id, p_approve:approve, p_reason:approve ? null : reason.value.trim()
        });
        if (error) throw error;
        if (current()) {
          dialog.close();
          await loadProfileCorrectionReview();
          if (staffBDG()) await loadDrivers();
        }
      } catch (error) {
        if (current()) status.textContent = error.message || "Keputusan gagal disimpan.";
      } finally {
        submitting = accept.disabled = reject.disabled = exit.disabled = false;
      }
    };
    const accept = operationButton("Setujui", () => decide(true));
    accept.className = "primary bdg-vehicle-save";
    const reject = operationButton("Tolak", () => decide(false));
    reject.className = "primary bdg-correction-reject";
    const actions = operationNode("div");
    actions.className = "actions";
    actions.append(accept, reject);
    dialog.append(reasonLabel, actions);
  }
  dialog.append(status);
  dialog.oncancel = event => { if (submitting) event.preventDefault(); };
  dialog.onclose = () => dialog.remove();
  document.body.append(dialog);
  dialog.showModal();
}

let correctionNoticeVersion = 0;
async function loadCorrectionNotices() {
  const role = window.currentRole;
  const target = document.getElementById(
    staffBDG() ? "staffCorrectionNotices" : role === "driver" ? "driverCorrectionNotices" : "mitraCorrectionNotices"
  );
  const version = ++correctionNoticeVersion;
  target.replaceChildren();
  if (!staffBDG() && !["driver","partner_admin"].includes(role)) return;
  const {data, error} = await db.from("driver_correction_notifications").select("kind,created_at")
    .order("created_at", {ascending:false}).limit(5);
  if (error || !data.length || role !== window.currentRole || version !== correctionNoticeVersion) return;
  const labels = {
    submitted:"Usulan koreksi Driver baru diterima.",
    approved:"Usulan koreksi Driver disetujui.",
    rejected:"Usulan koreksi Driver ditolak.",
    profile_updated:"Profil Anda diperbarui setelah usulan koreksi disetujui."
  };
  const details = operationNode("details");
  const list = operationNode("ul");
  for (const row of data) {
    list.append(operationNode("li", labels[row.kind] + " · " + driverDate(row.created_at)));
  }
  details.append(operationNode("summary", "Notifikasi koreksi profil"), list);
  target.append(details);
}
