const startedAt = Date.now();
let tabEvents = 0;

const openCheck = () => chrome.tabs.create({ url: chrome.runtime.getURL('check.html') });

chrome.runtime.onInstalled.addListener(openCheck);
chrome.action.onClicked.addListener(openCheck);

chrome.tabs.onCreated.addListener(() => tabEvents++);
chrome.tabs.onRemoved.addListener(() => tabEvents++);
chrome.tabs.onUpdated.addListener(() => tabEvents++);
chrome.tabs.onActivated.addListener(() => tabEvents++);

chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (msg?.type === 'swPing') sendResponse({ startedAt, tabEvents });
});
