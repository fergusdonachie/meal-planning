import test from 'node:test';
import assert from 'node:assert/strict';
import { parseHTML } from 'linkedom';
import { searchUrl, isSearchFor, storeForUrl } from '../model.js';
import { readGrocerPage, inspectGrocerBasket, increaseGrocerBasket } from '../product-reader.js';

const tesco = `<ul id="list-content">
 <li data-testid="1" data-auto-available="true"><h2><a href="https://www.tesco.com/shop/en-GB/products/254918073">Tesco Basmati Rice 1Kg</a></h2>
  <p class="online-components-product-tile-price__text">£1.85</p><p class="online-components-product-tile-unit-price__subtext">£1.85/kg</p>
  <button aria-label="add 1 Tesco Basmati Rice 1Kg">Add</button></li>
 <li data-testid="2" data-auto-available="false"><h2><a href="https://www.tesco.com/shop/en-GB/products/256148174">Tesco Basmati Rice 2Kg</a></h2><span>This product's currently out of stock</span></li>
</ul>`;
const sainsburys = `<div data-testid="gw-product-card"><h2><a data-testid="gw-product-name" href="/groceries/product/sainsburys-basmati-rice-1kg" title="Sainsbury's Basmati Rice 1kg">Sainsbury's Basmati Rice 1kg</a></h2>
 <div data-testid="gw-product-retail-price"><span>£1.79</span><span>£1.79 / kg</span></div><button data-testid="gw-favourite-icon-empty" aria-label="Add to favourites: rice">Fav</button>
 <button data-testid="gw-add-to-basket" aria-label="Add Sainsbury's Basmati Rice 1kg to basket">Add</button></div>`;
function page(html, origin, href = origin + '/') {
  globalThis.document = parseHTML(`<html><body>${html}</body></html>`).document;
  globalThis.location = { origin, href, hostname: new URL(origin).hostname };
}

test('store search URLs match the pages each site settles on', () => {
  assert.equal(searchUrl('basmati rice', 'tesco'), 'https://www.tesco.com/shop/en-GB/search?query=basmati+rice');
  assert.equal(searchUrl('basmati rice', 'sainsburys'), 'https://www.sainsburys.co.uk/groceries/search?searchTerm=basmati+rice');
  assert.equal(isSearchFor('https://www.tesco.com/shop/en-GB/search?query=basmati%20rice', 'basmati rice', 'tesco'), true);
  assert.equal(isSearchFor('https://www.tesco.com/shop/en-GB/search?query=rice', 'basmati rice', 'tesco'), false);
  assert.equal(isSearchFor('https://groceries.morrisons.com/search?q=rice', 'rice', 'tesco'), false);
  assert.equal(storeForUrl('https://www.sainsburys.co.uk/groceries/x').id, 'sainsburys');
  assert.equal(storeForUrl('https://evil.example/'), null);
});

test('Tesco tiles give name, price, pack size and availability', () => {
  page(tesco, 'https://www.tesco.com');
  const [rice, gone] = readGrocerPage().products;
  assert.deepEqual([rice.name, rice.price, rice.size, rice.availability, rice.canAdd], ['Tesco Basmati Rice 1Kg', '£1.85', '1kg', 'addable', true]);
  assert.equal(rice.url, 'https://www.tesco.com/shop/en-GB/products/254918073');
  assert.equal(gone.availability, 'unavailable'); assert.equal(gone.canAdd, false);
});

test('Sainsbury’s tiles read prices and ignore the favourites button', () => {
  page(sainsburys, 'https://www.sainsburys.co.uk');
  const [rice] = readGrocerPage().products;
  assert.deepEqual([rice.price, rice.unitPrice, rice.size, rice.canAdd], ['£1.79', '£1.79 / kg', '1kg', true]);
  assert.deepEqual(inspectGrocerBasket(rice.url), { found: true, quantity: 0, canIncrease: true, unavailable: false });
  page(sainsburys, 'https://evil.example');
  assert.throws(() => readGrocerPage(), /Tesco or Sainsbury/);
});

test('an add is confirmed only when the product’s own counter rises by one', async () => {
  page(tesco, 'https://www.tesco.com');
  const url = 'https://www.tesco.com/shop/en-GB/products/254918073';
  const tile = document.querySelector('li');
  tile.querySelector('button').addEventListener('click', () => {
    const input = document.createElement('input'); input.setAttribute('type', 'number'); input.value = '1'; tile.append(input);
  });
  const added = await increaseGrocerBasket(url, 0, 3000);
  assert.deepEqual(added, { confirmed: true, quantity: 1, clicked: true });
  assert.equal(inspectGrocerBasket(url).quantity, 1);
  assert.equal((await increaseGrocerBasket(url, 0, 100)).clicked, false, 'stale expected count never clicks');
  await assert.rejects(increaseGrocerBasket('https://www.sainsburys.co.uk/groceries/product/x', 1), /different shop/);
});
