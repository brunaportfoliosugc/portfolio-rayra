// Sininho do topo: mensagens novas do portfólio e avisos no celular (notificações push).
// Servidor: supabase/avisos-push.sql e supabase/functions/push-avisos.
(function () {
  var VAPID_PUBLICA = 'BD-QclWhdnq9JPJ6-M0BJP0tBTScVORNYvfKXZzaLn8HEref3vvublbIsG7csc8tGRc7Iow_qJaksVL6MsGsH-o';
  var SW_URL = '/painel/sw.js', SW_ESCOPO = '/painel/';
  var VISTO = 'painel_mensagens_vistas';
  var el = function (id) { return document.getElementById(id); };
  var mensagens = [], carregou = false;

  function suportado() { return 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window; }
  function ehIOS() { return /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1); }
  function ehApp() { return navigator.standalone === true || matchMedia('(display-mode: standalone)').matches; }
  function visto() { try { return localStorage.getItem(VISTO) || ''; } catch (e) { return ''; } }
  function bytes(b64) {
    var s = atob((b64 + '='.repeat((4 - b64.length % 4) % 4)).replace(/-/g, '+').replace(/_/g, '/'));
    return Uint8Array.from(s, function (c) { return c.charCodeAt(0); });
  }

  function novas() { var v = visto(); return mensagens.filter(function (m) { return m.created_at > v; }); }
  function selo() { var n = novas().length; el('sinoSelo').hidden = !n; el('sinoSelo').textContent = n > 9 ? '9+' : n; }

  function desenharMensagens() {
    var lista = el('sinoLista');
    lista.textContent = '';
    if (!mensagens.length) { lista.innerHTML = '<p class="sino-vazio">Nenhuma mensagem do portfólio ainda.</p>'; return; }
    var v = visto();
    mensagens.slice(0, 5).forEach(function (m) {
      var b = document.createElement('button');
      b.type = 'button';
      b.className = 'sino-item' + (m.created_at > v ? ' novo' : '');
      var nome = document.createElement('b');
      nome.textContent = m.name || 'Sem nome';
      var quando = document.createElement('span');
      quando.textContent = new Date(m.created_at).toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' }) + (m.brand ? ' · ' + m.brand : '');
      b.append(nome, quando);
      b.onclick = function () {
        fechar();
        el('nvNum').click();
        setTimeout(function () { el('cMsgs').scrollIntoView({ behavior: 'smooth', block: 'start' }); }, 400);
      };
      lista.appendChild(b);
    });
  }

  async function carregarMensagens() {
    var r = await sb.from('portfolio_leads').select('name,brand,created_at').order('created_at', { ascending: false }).limit(20);
    if (r.error || !r.data) return;
    mensagens = r.data;
    carregou = true;
    selo();
    if (!el('sinoCaixa').hidden) desenharMensagens();
  }

  async function assinatura() {
    try { var reg = await navigator.serviceWorker.getRegistration(SW_ESCOPO); return reg ? await reg.pushManager.getSubscription() : null; }
    catch (e) { return null; }
  }

  function recado(texto) { el('pushStatus').textContent = texto; }
  function botoes(ativar, testar, desativar) { el('pushAtivar').hidden = !ativar; el('pushTestar').hidden = !testar; el('pushDesativar').hidden = !desativar; }

  async function estadoPush() {
    botoes(false, false, false);
    var t = await sb.from('painel_push_assinaturas').select('id').limit(1);
    if (t.error) return recado('Os avisos no celular ainda estão sendo ligados. Em breve o botão aparece aqui.');
    if (ehIOS() && !ehApp()) return recado('No iPhone: no Safari, toque em Compartilhar, depois em "Adicionar à Tela de Início". Abra o painel por esse ícone e volte aqui.');
    if (!suportado()) return recado('Este navegador não recebe notificações.');
    if (Notification.permission === 'denied') return recado('As notificações estão bloqueadas. Libere nos ajustes do aparelho.');
    var ligado = Notification.permission === 'granted' && !!(await assinatura());
    recado(ligado ? 'Ativados neste aparelho.' : 'Receba um aviso no celular quando chegar mensagem.');
    botoes(!ligado, ligado, ligado);
  }

  async function ativar() {
    try {
      // o pedido de permissão precisa vir direto do toque (exigência do iPhone)
      if (await Notification.requestPermission() !== 'granted') return estadoPush();
      recado('Ativando...');
      await navigator.serviceWorker.register(SW_URL, { scope: SW_ESCOPO });
      var reg = await navigator.serviceWorker.ready;
      var sub = await reg.pushManager.getSubscription() || await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(VAPID_PUBLICA) });
      var j = sub.toJSON();
      var r = await sb.from('painel_push_assinaturas').upsert({ endpoint: j.endpoint, p256dh: j.keys.p256dh, auth: j.keys.auth, aparelho: ehIOS() ? 'iPhone' : /android/i.test(navigator.userAgent) ? 'Android' : 'Computador' }, { onConflict: 'endpoint' });
      if (r.error) throw r.error;
      await estadoPush();
    } catch (e) { console.error(e); recado('Não consegui ativar. Tente de novo.'); botoes(true, false, false); }
  }

  async function testar() {
    recado('Enviando o teste...');
    var r = await sb.functions.invoke('push-avisos', { body: { acao: 'testar' } });
    recado(!r.error && r.data && r.data.enviadas ? 'Teste enviado. Confira o aparelho.' : 'O teste não saiu. Tente de novo em um minuto.');
  }

  async function desativar() {
    var sub = await assinatura();
    if (sub) { await sb.from('painel_push_assinaturas').delete().eq('endpoint', sub.endpoint); await sub.unsubscribe(); }
    estadoPush();
  }

  function fechar() { el('sinoCaixa').hidden = true; }
  el('sino').onclick = async function (e) {
    e.stopPropagation();
    if (!el('sinoCaixa').hidden) return fechar();
    el('sinoCaixa').hidden = false;
    if (!carregou) await carregarMensagens();
    desenharMensagens();
    if (mensagens.length) { try { localStorage.setItem(VISTO, mensagens[0].created_at); } catch (err) {} }
    selo();
    estadoPush();
  };
  el('sinoCaixa').onclick = function (e) { e.stopPropagation(); };
  document.addEventListener('click', fechar);
  el('pushAtivar').onclick = ativar;
  el('pushTestar').onclick = testar;
  el('pushDesativar').onclick = desativar;
  el('perfil').onclick = function () { fechar(); el('trocarSenha').click(); };

  sb.auth.getSession().then(function (r) { if (r.data.session) carregarMensagens(); });
  sb.auth.onAuthStateChange(function (ev) { if (ev === 'SIGNED_IN') carregarMensagens(); });
  setInterval(function () { if (!document.hidden && !el('app').hidden) carregarMensagens(); }, 120000);
})();
