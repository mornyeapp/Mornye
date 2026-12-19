'use strict';

const endpoint = 'http://127.0.0.1:47821/v1/';
const labels = {
  play: 'Play', pause: 'Pause', playPause: 'Play/Pause', next: 'Next',
  previous: 'Previous', lyrics: 'Lyrics', showLyrics: 'Lyrics on',
  hideLyrics: 'Lyrics off', volumeUp: 'Vol +', volumeDown: 'Vol -',
  shuffle: 'Shuffle', repeat: 'Repeat', nowPlaying: 'Playing',
};

function choice(settings) {
  return Object.hasOwn(labels, settings?.command) ? settings.command : 'playPause';
}

function clock(ms) {
  const seconds = Math.floor(Math.max(0, ms || 0) / 1000);
  return Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0');
}

function title(command, player, offline) {
  const name = labels[command];
  if (!player) return name + '\n' + offline;
  switch (command) {
    case 'playPause': return player.playing ? 'Pause' : 'Play';
    case 'shuffle':
    case 'lyrics': return name + (player[command] ? '\nOn' : '\nOff');
    case 'repeat': return name + '\n' + ({ one: 'One', all: 'All' }[player.repeat] || 'Off');
    case 'volumeUp':
    case 'volumeDown':
      return name + (player.volume == null ? '' : '\n' + Math.round(player.volume * 100) + '%');
    case 'nowPlaying': {
      if (!player.title) return 'No track';
      const line = text => {
        const chars = Array.from((text || '').replace(/\s+/g, ' '));
        return chars.length <= 11 ? chars.join('') : chars.slice(0, 10).join('') + '…';
      };
      return [line(player.title), line(player.artist), clock(player.positionMs) +
        (player.durationMs ? '/' + clock(player.durationMs) : '')].join('\n');
    }
    default: return name;
  }
}

function connect(socket, uuid, registration) {
  const keys = new Map();
  let token = '';
  let timer;
  let inFlight = false;
  let artwork;
  let retryCoverAt = 0;
  let image;
  const send = (event, context, payload) => {
    if (socket.readyState === 1) socket.send(JSON.stringify({ event, context, payload }));
  };

  async function call(operation, method = 'GET') {
    if (!token) throw new Error('Set token');
    const response = await fetch(endpoint + operation, {
      method, headers: { Authorization: 'Bearer ' + token },
      signal: AbortSignal.timeout(2500), redirect: 'error',
    });
    if (response.status === 401) throw new Error('Set token');
    if (!response.ok) throw new Error('Offline');
    return response.json();
  }

  function schedule(delay = 0) {
    clearTimeout(timer);
    if (keys.size && socket.readyState === 1) timer = setTimeout(update, delay);
  }

  async function update() {
    if (inFlight) return;
    inFlight = true;
    const session = token;
    let player;
    let offline;
    try {
      player = await call('player');
      if (player.artwork && (player.artwork !== artwork || (!image && Date.now() >= retryCoverAt)) &&
          [...keys.values()].some(key => key.command === 'nowPlaying')) {
        const cover = await call('artwork').catch(() => null);
        artwork = player.artwork;
        image = cover?.image || '';
        retryCoverAt = Date.now() + 10000;
      }
    } catch (error) {
      offline = error.message === 'Set token' ? 'Set token' : 'Offline';
    }
    inFlight = false;
    if (session !== token) return schedule();
    for (const [context, key] of keys) {
      const text = title(key.command, player, offline);
      const cover = key.command === 'nowPlaying' && player?.artwork ? image : '';
      if (key.text !== text) send('setTitle', context, { title: text, target: 0 });
      if (key.image !== cover) send('setImage', context, { image: cover, target: 0 });
      key.text = text;
      key.image = cover;
    }
    if (token) schedule(player ? 1000 : 3500);
  }

  socket.addEventListener('open', () => {
    socket.send(JSON.stringify({ event: registration, uuid }));
    send('getGlobalSettings', uuid);
  });
  socket.addEventListener('message', async ({ data }) => {
    const { event, context, payload } = JSON.parse(data);
    switch (event) {
      case 'didReceiveGlobalSettings':
        token = payload.settings?.token || '';
        schedule();
        break;
      case 'sendToPlugin':
        if (typeof payload?.token !== 'string') break;
        token = payload.token.trim();
        send('setGlobalSettings', uuid, { token });
        schedule();
        break;
      case 'willAppear':
      case 'didReceiveSettings':
        if (event === 'willAppear' || keys.has(context)) {
          keys.set(context, { command: choice(payload.settings) });
          schedule();
        }
        break;
      case 'willDisappear':
        keys.delete(context);
        if (!keys.size) clearTimeout(timer);
        break;
      case 'keyDown': {
        const command = choice(payload.settings || keys.get(context));
        try {
          await call(command === 'nowPlaying' ? 'playPause' : command, 'POST');
          schedule(120);
        } catch {
          send('showAlert', context);
          schedule();
        }
        break;
      }
    }
  });
  socket.addEventListener('close', () => {
    clearTimeout(timer);
    keys.clear();
  });
}

if (require.main === module) {
  const arg = name => process.argv[process.argv.indexOf(name) + 1];
  const socket = new WebSocket('ws://127.0.0.1:' + Number(arg('-port')));
  connect(socket, arg('-pluginUUID'), arg('-registerEvent'));
}

module.exports = { connect, title, choice };
