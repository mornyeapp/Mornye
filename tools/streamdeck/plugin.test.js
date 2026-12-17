'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { setTimeout: delay } = require('node:timers/promises');
const { connect, choice, title } = require('./com.zarz.mornye.sdPlugin/plugin');

class Deck extends EventTarget {
  readyState = 1;
  sent = [];
  send(data) { this.sent.push(JSON.parse(data)); }
  receive(event, context, payload) {
    const data = JSON.stringify({ event, context, payload });
    this.dispatchEvent(new MessageEvent('message', { data }));
  }
}

test('registration, authenticated controls, visible status and token removal', async t => {
  const deck = new Deck();
  t.after(() => deck.dispatchEvent(new Event('close')));
  const headers = [];
  const requests = [];
  const mock = t.mock.method(global, 'fetch', async (address, options) => {
    assert.equal(options.redirect, 'error');
    headers.push(options.headers.Authorization);
    requests.push([address, options.method]);
    return Response.json(address.endsWith('/artwork')
      ? { image: 'data:image/png;base64,AA==' }
      : { playing: true, title: 'Song', artist: 'Artist', artwork: 'cover',
          positionMs: 65000, durationMs: 240000 });
  });
  connect(deck, 'plugin-id', 'registerPlugin');
  deck.dispatchEvent(new Event('open'));
  assert.deepEqual(deck.sent[0], { event: 'registerPlugin', uuid: 'plugin-id' });
  assert.equal(deck.sent[1].event, 'getGlobalSettings');
  deck.receive('willAppear', 'display', { settings: { command: 'nowPlaying' } });
  await delay(15);
  assert.equal(mock.mock.callCount(), 0);
  deck.receive('didReceiveGlobalSettings', 'plugin-id', { settings: { token: 'example' } });
  await delay(30);
  assert.ok(deck.sent.some(m => m.event === 'setTitle' && m.payload.title === 'Song\nArtist\n1:05/4:00'));
  assert.ok(deck.sent.some(m => m.event === 'setImage' && m.payload.image?.startsWith('data:image/png')));
  for (const command of ['playPause', 'play', 'pause', 'next', 'previous', 'volumeUp', 'volumeDown',
    'lyrics', 'showLyrics', 'hideLyrics', 'shuffle', 'repeat', 'nowPlaying']) {
    deck.receive('keyDown', 'button', { settings: { command } });
    const op = command === 'nowPlaying' ? 'playPause' : command;
    assert.deepEqual(requests.at(-1), ['http://127.0.0.1:47821/v1/' + op, 'POST']);
  }
  assert.ok(headers.every(value => value === 'Bearer example'));
  assert.equal(JSON.stringify(deck.sent).includes('example'), false);
  const before = requests.length;
  deck.receive('sendToPlugin', 'display', { token: '' });
  deck.receive('keyDown', 'button', { settings: { command: 'next' } });
  await delay(15);
  assert.equal(requests.length, before);
  assert.ok(deck.sent.some(m => m.event === 'showAlert'));
  deck.receive('willDisappear', 'display', {});
});

test('feedback labels and fixed commands', () => {
  assert.equal(choice({ command: '../anything' }), 'playPause');
  assert.equal(title('volumeUp', { volume: 0.6 }), 'Vol +\n60%');
  assert.equal(title('repeat', { repeat: 'one' }), 'Repeat\nOne');
  assert.equal(title('lyrics', { lyrics: true }), 'Lyrics\nOn');
  assert.equal(title('shuffle', { shuffle: false }), 'Shuffle\nOff');
});
