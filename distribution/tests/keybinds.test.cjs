const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const assert = require('node:assert/strict'), { test } = require('node:test');

const root = path.resolve(__dirname, '../..'), context = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(root, 'shell/services/Keybinds.js'), 'utf8')
    .replace(/^\.pragma library\s*/, ''), context);
const K = context, plain = value => JSON.parse(JSON.stringify(value));

test('one action keeps its mouse, wheel and keyboard combinations in one group', () => {
    const bind = (key, mouse) => ({
        key, mouse, modmask: 64, submap: '', dispatcher: 'global', arg: '',
        description: 'Windows: Drag window'
    });
    const groups = K.fromHyprland([bind('Z', true), bind('mouse:272', true), bind('mouse_down', false)]);
    assert.equal(groups.length, 1);
    assert.deepEqual(plain(groups[0].shortcuts), ['Super + Z', 'Super + Left mouse button', 'Super + Wheel down']);
    assert.deepEqual(plain(groups[0].rawShortcuts), ['SUPER + Z', 'SUPER + mouse:272', 'SUPER + mouse_down']);
});

test('the canonical spelling folds modifier order and mouse key names', () => {
    assert.equal(K.canonical('CTRL + SUPER + mouse_up'), 'Ctrl + Super + Wheel up');
    assert.equal(K.canonical('Super + Ctrl + Wheel up'), 'Ctrl + Super + Wheel up');
    assert.equal(K.canonical('SUPER + mouse:272'), 'Super + Left mouse button');
    assert.equal(K.canonical('Super + Left mouse button'), 'Super + Left mouse button');
    assert.equal(K.canonical('SUPER + SUPER_L'), 'Super');
});

test('a modifier-only value is told apart from a full combination', () => {
    assert.equal(K.isModifierOnly('SUPER + SUPER_L'), true);
    assert.equal(K.isModifierOnly('CTRL + Super'), true);
    assert.equal(K.isModifierOnly('SUPER + M'), false);
    assert.equal(K.isModifierOnly('mouse_up'), false);
});

test('an edited list keeps one spelling of each combination', () => {
    const keys = K.appendCombo(['SUPER + Q'], 'Super + Q');
    assert.deepEqual(plain(keys), ['SUPER + Q']);
    const added = K.appendCombo(keys, 'CTRL + SUPER + mouse_up');
    assert.deepEqual(plain(added), ['SUPER + Q', 'CTRL + SUPER + mouse_up']);
    assert.deepEqual(plain(K.withoutCombo(added, 'Super + Ctrl + Wheel up')), ['SUPER + Q']);
});
