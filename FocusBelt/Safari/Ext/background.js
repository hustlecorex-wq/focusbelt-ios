// Focus Belt for Safari. The content script (blocker.js) cannot talk to the app itself, so it asks
// here and this asks the app's extension handler, which reads the rules the app saved and counts
// every block. Nothing leaves the phone.
const B = typeof browser !== "undefined" ? browser : chrome;

async function native(msg) {
  try {
    return await B.runtime.sendNativeMessage("com.mikolas.focusbelt", msg);
  } catch (e) {
    return null;
  }
}

B.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (!msg || !msg.type) return false;
  native(msg).then((r) => sendResponse(r || {}));
  return true;
});
