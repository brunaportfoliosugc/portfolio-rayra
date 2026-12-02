/* ==========================================================================
   Leitor de roteiro: um só, usado pelo painel (aba UGC) e pelo link público
   /roteiro/. Não toca na página: recebe texto (ou o HTML do editor) e devolve
   as cenas reconhecidas.

   Formato reconhecido (o mesmo do botão "Inserir modelo de cena"):
     Cena 1 — Gancho
     Tempo: 0-5s
     Fala: ...
     Ação: ...
     Enquadramento: ...
     B-roll: ...
     Texto na tela: ...
   Linha solta continua o último campo usado. "Notas:" fecha as cenas.
   ========================================================================== */
(function (raiz) {
  'use strict';

  var CABECALHO = /^cena\s*(\d+)\s*[-–—:.]*\s*(.*)$/i;
  var NOTAS = /^notas(?:\s+de\s+grava[cç][aã]o)?\s*:\s*(.*)$/i;
  var ROTULOS = [
    ['fala', /^(?:fala|narra[cç][aã]o)\s*:\s*(.*)$/i],
    ['descricao_cena', /^(?:detalhes|cena|a[cç][aã]o|take|o que fazer)\s*:\s*(.*)$/i],
    ['tempo', /^(?:tempo|dura[cç][aã]o)\s*:\s*(.*)$/i],
    ['tipo', /^tipo\s*:\s*(.*)$/i],
    ['enquadramento', /^enquadramento\s*:\s*(.*)$/i],
    ['broll', /^b-?roll\s*:\s*(.*)$/i],
    ['texto_tela', /^texto(?:\s+na\s+tela)?\s*:\s*(.*)$/i],
    ['referencia', /^(?:refer[eê]ncia|ref)\s*:\s*(.*)$/i],
  ];
  var CAMPOS = ROTULOS.map(function (r) { return r[0]; });
  // campos de uma linha só: o que vier solto depois é detalhe da cena
  var UMA_LINHA = { tempo: true, tipo: true };

  function ler(texto) {
    var cenas = [];
    var notas = [];
    var link = '';
    var esperandoLink = false;
    var atual = null;
    var modo = null;

    String(texto || '').split(/\r?\n/).forEach(function (bruta) {
      var linha = bruta.trim();
      var m = linha.match(CABECALHO);
      if (m) {
        var nome = (m[2] || '').trim();
        atual = { numero: Number(m[1]), funcao_cena: nome && !/^fun[cç][aã]o$/i.test(nome) ? nome : '', linhas: {} };
        cenas.push(atual);
        modo = null;
        return;
      }
      m = linha.match(NOTAS);
      if (m) {
        atual = null;
        modo = 'notas';
        if (m[1]) notas.push(m[1]);
        return;
      }
      if (modo === 'notas') {
        if (linha) notas.push(linha);
        return;
      }
      if (!atual) {
        var ehRef = /^(?:v[ií]deo\s+de\s+)?(?:refer[eê]ncia|ref)\s*:/i.test(linha);
        var url = linha.match(/https?:\/\/[^\s<>"']+/);
        if (!link && url && (ehRef || esperandoLink)) link = url[0];
        esperandoLink = ehRef && !url;
        return;
      }
      for (var i = 0; i < ROTULOS.length; i++) {
        var achou = linha.match(ROTULOS[i][1]);
        if (!achou) continue;
        modo = ROTULOS[i][0];
        if (!atual.linhas[modo]) atual.linhas[modo] = [];
        if (achou[1]) {
          atual.linhas[modo].push(achou[1]);
          if (UMA_LINHA[modo]) modo = 'descricao_cena';
        }
        return;
      }
      if (!modo) return;
      if (!atual.linhas[modo]) atual.linhas[modo] = [];
      atual.linhas[modo].push(bruta);
    });

    cenas.forEach(function (c, i) {
      CAMPOS.forEach(function (k) {
        c[k] = (c.linhas[k] || []).join('\n').trim().replace(/\n{3,}/g, '\n\n');
      });
      if (!c.funcao_cena) c.funcao_cena = 'Cena ' + (c.numero || i + 1);
      delete c.linhas;
    });
    notas = notas.map(function (n) { return n.replace(/^[-•*]\s*/, ''); }).filter(Boolean);
    return { cenas: cenas, notas: notas, link: link };
  }

  // O editor guarda HTML: cada parágrafo/linha vira uma linha de texto.
  function htmlParaTexto(html) {
    if (typeof document === 'undefined') return String(html || '').replace(/<br\s*\/?>/gi, '\n').replace(/<\/(p|div|li|h[1-6])>/gi, '\n').replace(/<[^>]+>/g, '');
    var saida = '';
    function quebra() {
      if (saida && saida.charAt(saida.length - 1) !== '\n') saida += '\n';
    }
    function andar(no) {
      if (no.nodeType === 3) { saida += no.nodeValue; return; }
      if (no.nodeName === 'BR') { saida += '\n'; return; }
      var bloco = /^(P|DIV|LI|UL|OL|H[1-6]|BLOCKQUOTE)$/.test(no.nodeName);
      if (bloco) quebra();
      Array.prototype.forEach.call(no.childNodes, andar);
      if (bloco) quebra();
    }
    var aux = document.createElement('template');
    aux.innerHTML = html || '';
    Array.prototype.forEach.call(aux.content.childNodes, andar);
    return saida;
  }

  function lerHtml(html) {
    return ler(htmlParaTexto(html));
  }

  // Cenas no formato dos blocos editáveis do painel. "Tipo" e "Referência" ficam
  // anotados na ação, pra não perder nada.
  function paraBlocos(texto) {
    return ler(texto).cenas.map(function (c) {
      var acao = [c.descricao_cena, c.tipo && 'Tipo: ' + c.tipo, c.referencia && 'Referência: ' + c.referencia].filter(Boolean).join('\n');
      return { titulo: c.funcao_cena, tempo: c.tempo, fala: c.fala, acao: acao, enquadramento: c.enquadramento, broll: c.broll, texto: c.texto_tela };
    });
  }

  var MODELO_CENA = ['Cena {n} — Função', 'Tempo: ', 'Fala: ', 'Ação: ', 'Enquadramento: ', 'B-roll: ', 'Texto na tela: '].join('\n');

  raiz.RoteiroParser = { ler: ler, lerHtml: lerHtml, htmlParaTexto: htmlParaTexto, paraBlocos: paraBlocos, MODELO_CENA: MODELO_CENA };
  if (typeof module !== 'undefined' && module.exports) module.exports = raiz.RoteiroParser;
})(typeof window !== 'undefined' ? window : globalThis);
