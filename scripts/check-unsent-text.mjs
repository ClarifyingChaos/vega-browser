// Runs the unsent-text page script against a stand-in page.   node scripts/check-unsent-text.mjs
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const source = readFileSync(new URL('../Packages/NookWeb/Sources/NookWeb/Resources/unsent-text.js', import.meta.url), 'utf8');
assert.ok(source.startsWith('// Nook'), 'a script without this start never reaches a tab');
const listeners = {}, sent = [];
new Function('addEventListener', 'webkit', 'setTimeout', source)(
  (type, run) => { listeners[type] = run; },
  { messageHandlers: { vegaUnsentText: { postMessage: (message) => sent.push(message.dirty) } } },
  (run) => run());

const type = (box, isTrusted = true) => listeners.input({ isTrusted, composedPath: () => [box] });
const mail = { tagName: 'TEXTAREA', value: '', isConnected: true };

type({ tagName: 'INPUT', value: 'cats', isConnected: true });
mail.value = 'Dear'; type(mail, false);
assert.deepEqual(sent, [], 'a search field and a page-made event do not count');
type(mail);
type(mail);
assert.deepEqual(sent, [true], 'typing in a text box is told once');
mail.value = '  '; listeners.click();
assert.deepEqual(sent, [true, false], 'an emptied box is let go after a click');
const editor = { tagName: 'DIV', isContentEditable: true, textContent: 'Draft', isConnected: true };
type(editor); editor.isConnected = false; listeners.submit();
assert.deepEqual(sent, [true, false, true, false], 'an editor counts until it is gone');
console.log('unsent text: all checks passed');
