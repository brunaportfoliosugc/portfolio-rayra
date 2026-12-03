// Service worker do painel: só recebe as notificações push e mostra no celular.
// Não guarda nada em cache, pra o painel sempre abrir na versão mais nova.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('push', (event) => {
  let dados = {};
  try { dados = event.data ? event.data.json() : {}; } catch (e) { dados = { corpo: event.data ? event.data.text() : '' }; }
  event.waitUntil(self.registration.showNotification(dados.titulo || 'Painel Creator', {
    body: dados.corpo || '',
    icon: '/painel/icons/icone-192.png',
    badge: '/painel/icons/icone-192.png',
    tag: dados.tag || undefined,
    data: { url: dados.url || '/painel/' },
  }));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const destino = (event.notification.data && event.notification.data.url) || '/painel/';
  event.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((janelas) => {
    const aberta = janelas.find((j) => j.url.includes('/painel'));
    return aberta ? aberta.focus() : self.clients.openWindow(destino);
  }));
});
