import { APP_ORIGIN, STORES, validateImport } from './model.js';

chrome.storage.local.setAccessLevel({ accessLevel: 'TRUSTED_CONTEXTS' }).catch(() => {});
chrome.sidePanel.setPanelBehavior({ openPanelOnActionClick: true }).catch(() => {});
chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message?.type !== 'weekly-table-import') return;
  let origin;
  try { origin = new URL(sender.url).origin; } catch { return; }
  if (sender.id !== chrome.runtime.id || origin !== APP_ORIGIN || !sender.tab) return;
  (async () => {
    try {
      const shoppingList = validateImport(message.payload);
      // Importing a new week resets checked-off items; preferred products survive.
      const store = STORES[message.payload?.store] ? { store: message.payload.store } : {};
      await chrome.storage.local.set({ shoppingList, checked: {}, activeIngredient: null, queries: {}, batch: null, ...store });
      sendResponse({ ok: true, count: shoppingList.items.length });
    } catch (error) { sendResponse({ ok: false, error: error.message }); }
  })();
  return true;
});
