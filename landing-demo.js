(() => {
  const find = suffix => document.getElementById('bdgDemo' + suffix);
  const arrival = find('Arrival');
  const commission = find('Commission');
  const driver = find('Driver');
  const form = find('Form');
  const mode = find('Mode');
  const notes = find('Notes');
  const manual = find('Manual');
  const amount = find('Amount');
  const receiptInputs = Array.from(notes.querySelectorAll('input'));
  const [firstReceipt, secondReceipt, percent] = receiptInputs;
  const total = find('Total');
  const payment = find('Payment');
  const pay = find('Pay');
  const rupiah = new Intl.NumberFormat('id-ID', {maximumFractionDigits: 0});

  function updateTotal() {
    const useManual = mode.value === 'manual';
    notes.hidden = useManual;
    manual.hidden = !useManual;
    receiptInputs.forEach(input => { input.disabled = useManual; });
    amount.disabled = !useManual;

    if (!form.checkValidity()) {
      total.textContent = '—';
      return;
    }
    const value = useManual ? amount.valueAsNumber :
      Math.round((firstReceipt.valueAsNumber + secondReceipt.valueAsNumber) * percent.valueAsNumber / 100);
    total.textContent = 'Rp ' + rupiah.format(value);
  }

  function moveTo(from, to) {
    from.hidden = true;
    to.hidden = false;
    to.querySelector('h3').focus();
  }

  find('Record').addEventListener('click', () => moveTo(arrival, commission));
  form.addEventListener('input', updateTotal);
  form.addEventListener('submit', event => {
    event.preventDefault();
    find('DriverAmount').textContent = total.textContent;
    moveTo(commission, driver);
  });

  pay.addEventListener('click', () => {
    payment.textContent = 'Sudah dibayar · Pembayaran contoh tercatat di riwayat Driver.';
    pay.hidden = true;
    find('Reset').focus();
  });

  find('Reset').addEventListener('click', () => {
    form.reset();
    payment.textContent = 'Belum dibayar';
    pay.hidden = false;
    updateTotal();
    moveTo(driver, arrival);
  });
  updateTotal();
})();
