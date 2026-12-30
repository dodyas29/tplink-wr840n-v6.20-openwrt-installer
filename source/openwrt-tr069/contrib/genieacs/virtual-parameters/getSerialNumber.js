// Get Serial Number
let serialNumber = "";
let sn = "";
let hexPart = "";

let hexToText = (hex) => {
  let text = "";
  for (let i = 0; i < hex.length; i += 2) {
    let hexCode = hex.substr(i, 2);
    let charCode = parseInt(hexCode, 16);
    text += String.fromCharCode(charCode);
  }
  return text;
};
let isHexadecimal = (str) => {
  return /^[0-9A-Fa-f]+$/.test(str);
};
let ponmode = "";
let pon = declare("VirtualParameters.getponmode", {value: Date.now()});
if (pon.size && pon.value && pon.value[0]) {
  ponmode = String(pon.value[0]);
}
if (args[1] && args[1].value) {
  serialNumber = args[1].value[0];
  declare("DeviceID.SerialNumber", null, {value: serialNumber});
} else {
  let snvalue = declare("DeviceID.SerialNumber", {value: Date.now()});
  serialNumber = snvalue.value[0];
}
let pm = ponmode.toUpperCase();
if (!isHexadecimal(serialNumber)) {
  sn = serialNumber;
} else if (serialNumber.includes("40ee15")) {
  sn = serialNumber;
} else if (pm.includes("EPON")) {
  sn = serialNumber;
} else if (!pm.includes("GPON")) {
  sn = serialNumber;
} else {
  hexPart = serialNumber.substr(0, 8);
  let textPart = hexToText(hexPart);
  sn = textPart + serialNumber.substr(8);
}

return {writable: false, value: sn};
