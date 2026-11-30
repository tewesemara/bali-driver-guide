"use strict";

function normalizeWhatsApp(value) {
  let phone = String(value ?? "").trim().replace(/[\s-]/g, "");
  if (phone.startsWith("+62")) phone = phone.slice(1);
  else if (phone.startsWith("08")) phone = "62" + phone.slice(1);
  return /^628[1-9][0-9]{7,10}$/.test(phone) ? phone : "";
}
function normalizeImportPhone(value) {
  if (typeof value === "number" && Number.isSafeInteger(value) && String(value).startsWith("8")) {
    return normalizeWhatsApp("0" + value);
  }
  return normalizeWhatsApp(value);
}
self.onmessage = async ({data: {buffer, libraryUrl, integrity}}) => {
  try {
    const response = await fetch(libraryUrl, {integrity});
    if (!response.ok) throw Error("Pustaka Excel gagal dimuat.");
    const script = URL.createObjectURL(new Blob([await response.arrayBuffer()], {type:"text/javascript"}));
    try {
      importScripts(script);
    } finally {
      URL.revokeObjectURL(script);
    }
    const workbook=XLSX.read(buffer,{type:"array"});
    const sheet=workbook.Sheets[workbook.SheetNames[0]];
    const rows=XLSX.utils.sheet_to_json(sheet,{defval:"",raw:false});
    const rawRows=XLSX.utils.sheet_to_json(sheet,{defval:"",raw:true});
    if(!rows.length)throw Error("File tidak berisi data.");
    const cols={"nama driver":"name","whatsapp":"phone","kabupaten/kota":"kabupaten","alamat":"address","jenis kendaraan":"vehicle_type","nomor polisi":"plate_no","nomor sim":"license_no","nomor sim / ktp":"license_no"};
    const result=[];let invalid=0;
    for(const [index,row] of rows.entries()){
    const record={};
    for(const [heading,value] of Object.entries(row)){
    const key=cols[heading.trim().toLowerCase()];
    if(key==="phone")record.phone=normalizeWhatsApp(value)||normalizeImportPhone(rawRows[index]?.[heading]);
    else if(key)record[key]=String(value??"").trim();
    }
    if(!record.name||!record.phone){invalid++;continue;}result.push(record);}
    if(!result.length)throw Error("Tidak ada baris valid. Gunakan judul Nama Driver dan WhatsApp, serta nomor Indonesia yang valid. Format kolom WhatsApp sebagai teks.");
    self.postMessage({rows:result, invalid});
  } catch (error) {
    self.postMessage({error:error.message});
  }
};
