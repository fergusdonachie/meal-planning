// Self-contained so Chrome can inject this exact function into the current page.
// Reads product content only: no cookies, account details, private endpoints or page scripts.
export function readMorrisonsPage() {
  if (location.origin !== 'https://groceries.morrisons.com') throw new Error('Open a Morrisons groceries page first.');
  const clean = (value) => (value || '').replace(/\s+/g, ' ').trim();
  const canonical = (value) => {
    try {
      const url = new URL(value, location.origin);
      if (url.origin !== location.origin || !/^\/products\/[a-z0-9-]+\/\d+\/?$/i.test(url.pathname)) return null;
      return url.origin + url.pathname.replace(/\/$/, '');
    } catch { return null; }
  };
  const enabled = (button) => button && !button.disabled && button.getAttribute('aria-disabled') !== 'true';
  const products = [];
  const seen = new Set();
  for (const card of document.querySelectorAll('.product-card-container')) {
    const title = card.querySelector('[data-test="fop-title"]');
    const link = title?.closest('a') || card.querySelector('[data-test="fop-product-link"][aria-hidden="false"]');
    const url = canonical(link?.getAttribute('href'));
    if (!url || seen.has(url)) continue;
    seen.add(url);
    const name = clean(title?.textContent || link?.textContent);
    if (!name) continue;
    const sizeContainer = card.querySelector('[data-test="fop-size"]');
    const size = clean(sizeContainer?.querySelector('span:not(.salt-vc)')?.textContent);
    const buttons = [...card.querySelectorAll('button')];
    const add = card.querySelector('button[data-test="counter:increment"]') || buttons.find((button) => /^add\b.*\bto basket$/i.test(button.getAttribute('aria-label') || ''));
    const unavailable = /(out of stock|unavailable|not available)/i.test(clean(card.textContent));
    products.push({ url, name, size, price: clean(card.querySelector('[data-test="fop-price"]')?.textContent),
      unitPrice: clean(card.querySelector('[data-test="fop-price-per-unit"]')?.textContent),
      offer: clean(card.querySelector('[data-test="fop-offer-text"]')?.textContent),
      availability: unavailable ? 'unavailable' : enabled(add) ? 'addable' : 'unknown',
      checkedAt: new Date().toISOString(), canAdd: Boolean(enabled(add) && !unavailable), source: 'current-page' });
  }
  // Product pages may provide richer brand/size data via public structured data.
  const collect = (value) => {
    if (Array.isArray(value)) { value.forEach(collect); return; }
    if (!value || typeof value !== 'object') return;
    if (value['@graph']) collect(value['@graph']);
    if (![value['@type']].flat().includes('Product')) return;
    const url = canonical(value.url || location.href);
    if (!url || seen.has(url) || !value.name) return;
    seen.add(url);
    const offers = [value.offers].flat().filter(Boolean);
    const offer = offers[0];
    products.push({ url, name: clean(String(value.name)), brand: clean(typeof value.brand === 'string' ? value.brand : value.brand?.name),
      size: clean(typeof value.size === 'string' ? value.size : ''),
      price: offer?.priceCurrency === 'GBP' && offer?.price != null ? `£${Number(offer.price).toFixed(2)}` : '',
      availability: /OutOfStock|SoldOut/.test(offer?.availability || '') ? 'unavailable' : 'unknown',
      checkedAt: new Date().toISOString(), canAdd: false, source: 'structured-data' });
  };
  for (const script of document.querySelectorAll('script[type="application/ld+json"]')) {
    try { collect(JSON.parse(script.textContent)); } catch { /* Ignore invalid optional metadata. */ }
  }
  return { url: location.href, checkedAt: new Date().toISOString(), products: products.slice(0, 150) };
}

// Read the exact product's visible basket counter, using Morrisons' current controls.
export function inspectBasketProduct(productUrl) {
  if (location.origin !== 'https://groceries.morrisons.com') throw new Error('Open Morrisons first.');
  const canonical = (href) => {
    try { const url = new URL(href, location.origin); return url.origin + url.pathname.replace(/\/$/, ''); } catch { return ''; }
  };
  for (const card of document.querySelectorAll('.product-card-container')) {
    if (![...card.querySelectorAll('a[href]')].some((link) => canonical(link.getAttribute('href')) === productUrl)) continue;
    const input = card.querySelector('input[data-test="quantity-in-basket"]');
    const add = card.querySelector('button[data-test="counter-button"][aria-label^="Add "]');
    const increment = card.querySelector('button[data-test="counter:increment"]');
    const button = input ? increment : add;
    const enabled = button && !button.disabled && button.getAttribute('aria-disabled') !== 'true';
    const unavailable = /(out of stock|unavailable|not available)/i.test(card.textContent);
    const value = input ? input.value : add ? '0' : '';
    const quantity = /^\d+$/.test(value) ? Number(value) : null;
    return { found: true, quantity, canIncrease: Boolean(enabled && !unavailable), unavailable };
  }
  return { found: false, quantity: null, canIncrease: false };
}

// One click only, followed by a bounded wait for the exact product's counter.
export async function increaseBasketProduct(productUrl, expectedBefore, timeoutMs = 10000) {
  if (location.origin !== 'https://groceries.morrisons.com') throw new Error('Open Morrisons first.');
  if (!/^https:\/\/groceries\.morrisons\.com\/products\/[a-z0-9-]+\/\d+$/i.test(productUrl)) throw new Error('Invalid Morrisons product.');
  const findCard = () => [...document.querySelectorAll('.product-card-container')].find((card) => [...card.querySelectorAll('a[href]')].some((link) => {
    const url = new URL(link.getAttribute('href'), location.origin);
    return url.origin + url.pathname.replace(/\/$/, '') === productUrl;
  }));
  const read = () => {
    const card = findCard();
    const input = card?.querySelector('input[data-test="quantity-in-basket"]');
    const add = card?.querySelector('button[data-test="counter-button"][aria-label^="Add "]');
    const raw = input ? input.value : add ? '0' : '';
    return { card, quantity: /^\d+$/.test(raw) ? Number(raw) : null };
  };
  const initial = read();
  if (!initial.card || initial.quantity !== expectedBefore) return { confirmed: false, quantity: initial.quantity, clicked: false };
  const button = expectedBefore === 0
    ? initial.card.querySelector('button[data-test="counter-button"][aria-label^="Add "]')
    : initial.card.querySelector('button[data-test="counter:increment"]');
  if (!button || button.disabled || button.getAttribute('aria-disabled') === 'true' || button.closest('[hidden]')) return { confirmed: false, quantity: expectedBefore, clicked: false };
  if (/(out of stock|unavailable|not available)/i.test(initial.card.textContent)) return { confirmed: false, quantity: expectedBefore, clicked: false };
  button.click();
  const deadline = Date.now() + Math.min(timeoutMs, 15000);
  let stableSince = null;
  while (Date.now() < deadline) {
    const current = read();
    if (current.quantity === expectedBefore + 1) {
      stableSince ??= Date.now();
      // Allow optimistic changes to settle before moving on to the next pack.
      if (Date.now() - stableSince >= 1000) return { confirmed: true, quantity: current.quantity, clicked: true };
    } else {
      stableSince = null;
      if (current.quantity != null && current.quantity !== expectedBefore) return { confirmed: false, quantity: current.quantity, clicked: true };
    }
    await new Promise((resolve) => setTimeout(resolve, 150));
  }
  return { confirmed: false, quantity: read().quantity, clicked: true };
}

// Tesco and Sainsbury's. Each function below is injected on its own, so each carries its own
// small site table. Tiles are found by the sites' stable test ids and component class names.
export function readGrocerPage() {
  const sites = {
    'www.tesco.com': { card: '#list-content > li, li[data-auto-available]', title: 'h2 a[href*="/products/"]', path: /^\/(?:shop|groceries)\/en-GB\/products\/\d+\/?$/,
      price: '.online-components-product-tile-price__text', unitPrice: '.online-components-product-tile-unit-price__subtext',
      offer: '.online-components-product-tile-clubcard-promotion__wrapper', add: 'button[aria-label^="add 1 " i]',
      gone: (card) => card.getAttribute('data-auto-available') === 'false' || !!card.querySelector('.online-components-product-tile-groceries-unavailable-product-message__status-message') },
    'www.sainsburys.co.uk': { card: '[data-testid="gw-product-card"]', title: 'a[data-testid="gw-product-name"]', path: /^\/(?:groceries|gol-ui)\/product\/[a-z0-9-]+\/?$/i,
      price: '[data-testid="gw-product-retail-price"] > :first-child', unitPrice: '[data-testid="gw-product-retail-price"] > :nth-child(2)',
      offer: '[data-testid="gw-product-contextual-price"], [data-testid="gw-product-promotion-badges"]', add: 'button[data-testid="gw-add-to-basket"]', gone: () => false },
  };
  const site = sites[location.hostname];
  if (!site) throw new Error('Open a Tesco or Sainsbury’s groceries page first.');
  const clean = (value) => (value || '').replace(/\s+/g, ' ').trim();
  const canonical = (value) => {
    try {
      const url = new URL(value, location.origin);
      return url.origin === location.origin && site.path.test(url.pathname) ? url.origin + url.pathname.replace(/\/$/, '') : null;
    } catch { return null; }
  };
  const enabled = (button) => button && !button.disabled && button.getAttribute('aria-disabled') !== 'true';
  const products = [], seen = new Set();
  for (const card of document.querySelectorAll(site.card)) {
    const title = card.querySelector(site.title);
    const url = canonical(title?.getAttribute('href'));
    if (!url || seen.has(url)) continue;
    seen.add(url);
    const name = clean(title.getAttribute('title') || title.textContent);
    if (!name) continue;
    // Neither site shows pack size separately; it ends the product name ("Basmati Rice 1Kg").
    const size = (name.match(/(\d+(?:\.\d+)?\s?(?:kg|g|ml|cl|l))$/i)?.[1] || '').replace(/\s/g, '').toLowerCase();
    const add = card.querySelector(site.add);
    const unavailable = site.gone(card) || /(out of stock|unavailable|not available)/i.test(clean(card.textContent));
    products.push({ url, name, size, price: clean(card.querySelector(site.price)?.textContent),
      unitPrice: clean(card.querySelector(site.unitPrice)?.textContent),
      offer: clean(card.querySelector(site.offer)?.textContent).replace(/ Offer valid.*$/i, ''),
      availability: unavailable ? 'unavailable' : enabled(add) ? 'addable' : 'unknown',
      checkedAt: new Date().toISOString(), canAdd: Boolean(enabled(add) && !unavailable), source: 'current-page' });
  }
  return { url: location.href, checkedAt: new Date().toISOString(), products: products.slice(0, 150) };
}

// The product's basket count: 0 while only "Add" shows, the stepper's number once it is in the basket.
export function inspectGrocerBasket(productUrl) {
  const sites = { 'www.tesco.com': ['#list-content > li, li[data-auto-available]', 'button[aria-label^="add 1 " i]'],
    'www.sainsburys.co.uk': ['[data-testid="gw-product-card"]', 'button[data-testid="gw-add-to-basket"]'] };
  const site = sites[location.hostname];
  if (!site) throw new Error('Open Tesco or Sainsbury’s first.');
  const canonical = (href) => { try { const url = new URL(href, location.origin); return url.origin + url.pathname.replace(/\/$/, ''); } catch { return ''; } };
  const card = [...document.querySelectorAll(site[0])].find((node) => [...node.querySelectorAll('a[href]')].some((link) => canonical(link.getAttribute('href')) === productUrl));
  if (!card) return { found: false, quantity: null, canIncrease: false };
  const input = card.querySelector('input[type="number"], input[inputmode="numeric"], input[name*="quantity" i], input[data-testid*="quantity" i], input[aria-label*="quantity" i]');
  const add = card.querySelector(site[1]);
  const increment = input && [...card.querySelectorAll('button')].find((button) => site[1] && button.matches(site[1]) || /(increase|increment|add one|add 1|plus)/i.test(`${button.getAttribute('aria-label')} ${button.dataset.testid}`));
  const button = input ? increment : add;
  const enabled = button && !button.disabled && button.getAttribute('aria-disabled') !== 'true';
  const unavailable = /(out of stock|unavailable|not available)/i.test(card.textContent);
  const raw = input ? input.value : add ? '0' : '';
  return { found: true, quantity: /^\d+$/.test(raw) ? Number(raw) : null, canIncrease: Boolean(enabled && !unavailable), unavailable };
}

// One click only, then a bounded wait for that product's count to rise by exactly one.
export async function increaseGrocerBasket(productUrl, expectedBefore, timeoutMs = 10000) {
  const sites = { 'www.tesco.com': ['#list-content > li, li[data-auto-available]', 'button[aria-label^="add 1 " i]'],
    'www.sainsburys.co.uk': ['[data-testid="gw-product-card"]', 'button[data-testid="gw-add-to-basket"]'] };
  const site = sites[location.hostname];
  if (!site) throw new Error('Open Tesco or Sainsbury’s first.');
  if (!productUrl.startsWith(location.origin + '/')) throw new Error('That product belongs to a different shop.');
  const canonical = (href) => { try { const url = new URL(href, location.origin); return url.origin + url.pathname.replace(/\/$/, ''); } catch { return ''; } };
  const read = () => {
    const card = [...document.querySelectorAll(site[0])].find((node) => [...node.querySelectorAll('a[href]')].some((link) => canonical(link.getAttribute('href')) === productUrl));
    const input = card?.querySelector('input[type="number"], input[inputmode="numeric"], input[name*="quantity" i], input[data-testid*="quantity" i], input[aria-label*="quantity" i]');
    const add = card?.querySelector(site[1]);
    const raw = input ? input.value : add ? '0' : '';
    return { card, input, add, quantity: /^\d+$/.test(raw) ? Number(raw) : null };
  };
  const initial = read();
  if (!initial.card || initial.quantity !== expectedBefore) return { confirmed: false, quantity: initial.quantity, clicked: false };
  const button = initial.input
    ? [...initial.card.querySelectorAll('button')].find((node) => node.matches(site[1]) || /(increase|increment|add one|add 1|plus)/i.test(`${node.getAttribute('aria-label')} ${node.dataset.testid}`))
    : initial.add;
  if (!button || button.disabled || button.getAttribute('aria-disabled') === 'true' || button.closest('[hidden]')) return { confirmed: false, quantity: expectedBefore, clicked: false };
  if (/(out of stock|unavailable|not available)/i.test(initial.card.textContent)) return { confirmed: false, quantity: expectedBefore, clicked: false };
  button.click();
  const deadline = Date.now() + Math.min(timeoutMs, 15000);
  let stableSince = null;
  while (Date.now() < deadline) {
    const current = read();
    if (current.quantity === expectedBefore + 1) {
      stableSince ??= Date.now();
      if (Date.now() - stableSince >= 1000) return { confirmed: true, quantity: current.quantity, clicked: true };
    } else {
      stableSince = null;
      if (current.quantity != null && current.quantity !== expectedBefore) return { confirmed: false, quantity: current.quantity, clicked: true };
    }
    await new Promise((resolve) => setTimeout(resolve, 150));
  }
  return { confirmed: false, quantity: read().quantity, clicked: true };
}
