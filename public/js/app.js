/* IDE+ v2 — aplicativo (uma página, rotas por #hash) */
(() => {
  'use strict';

  // ================= Utilidades =================
  const $ = (s, el = document) => el.querySelector(s);
  const h = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  // "Pr. João Silva" → "Pr. João"
  const primeiroNome = (n) => {
    const p = String(n || '').trim().split(/\s+/);
    const titulo = /^(pr|pra|pb|ev|eva|dc|dca|diac|miss|bp|bispo|ap|apóstolo|pastor|pastora|irmão|irmã|ir|missionário|missionária|presb)\.?$/i;
    return titulo.test(p[0]) && p[1] ? p[0] + ' ' + p[1] : p[0];
  };
  const iniciais = (n) => String(n || '?').split(/\s+/).filter(Boolean).slice(0, 2).map((p) => p[0]).join('').toUpperCase();
  const dataBR = (d) => (d ? String(d).slice(0, 10).split('-').reverse().join('/') : '');
  const moeda = (v) => Number(v || 0).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
  const pct = (a, b) => (b ? Math.round((a / b) * 100) : 0);
  const MESES = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];
  const NIVEIS = { 0: 'Fornecedor', 1: 'Pastor Presidente', 2: 'Pastor Local', 3: 'Coordenador', 4: 'Líder / Equipe' };
  const STATUS = { CONVERTIDO: 'Novo convertido', DISCIPULADO: 'Em discipulado', BATIZADO: 'Batizado', AFASTADO: 'Afastado' };

  let eu = null;
  // Versão com que esta página foi carregada (vem no ?v= do script)
  const VERSAO_PAGINA = (document.currentScript && new URL(document.currentScript.src).searchParams.get('v')) || null;
  let recarregando = false;
  function verificarVersao(v) {
    if (!v || !VERSAO_PAGINA || v === VERSAO_PAGINA || recarregando) return;
    if (modal.open) return; // não interrompe quem está preenchendo um formulário
    recarregando = true;
    aviso('Nova versão do IDE+. Atualizando…');
    setTimeout(() => location.reload(), 700);
  }

  async function api(caminho, { metodo = 'GET', corpo } = {}) {
    const pedir = async () => {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 18000);
      try {
        const r = await fetch('/api' + caminho, {
          method: metodo,
          signal: controller.signal,
          headers: { 'Content-Type': 'application/json', 'X-IDE-Cliente': VERSAO_PAGINA || 'sem-versao', ...(localToken() ? { Authorization: 'Bearer ' + localToken() } : {}) },
          body: corpo ? JSON.stringify(corpo) : undefined
        });
        let dados = null;
        try { dados = await r.json(); } catch (e) { if (controller.signal.aborted) throw e; }
        return { r, dados };
      } catch (e) {
        if (controller.signal.aborted) throw new Error('O servidor demorou para responder. Tente novamente.');
        throw e;
      } finally { clearTimeout(timer); }
    };
    let resposta;
    try { resposta = await pedir(); }
    catch (e) {
      if (caminho === '/auth/login' || caminho === '/auth/me') {
        throw new Error(e.message === 'O servidor demorou para responder. Tente novamente.' ? e.message : 'Sem conexão com o servidor. Verifique a internet e tente novamente.');
      }
      if (metodo !== 'GET') throw new Error('Não foi possível confirmar o envio. Confira se o registro foi salvo antes de tentar novamente.');
      await new Promise((ok) => setTimeout(ok, 1200));
      try { resposta = await pedir(); }
      catch { throw new Error('Sem conexão com o servidor. Verifique a internet e tente de novo.'); }
    }
    const { r, dados } = resposta;
    verificarVersao(r.headers.get('X-IDE-Versao'));
    if (r.status === 401 && caminho !== '/auth/login') { sair(); throw new Error(dados?.erro || 'Sessão expirada.'); }
    if (r.status === 403 && dados?.trocar_senha) { trocarSenhaObrigatoria(); throw new Error(dados.erro); }
    if (!r.ok) { const e = new Error(dados?.erro || 'Não foi possível concluir.'); Object.assign(e, dados || {}); throw e; }
    return dados;
  }

  // Envia um arquivo (slides) sem passar por JSON
  async function enviarArquivo(arq) {
    if (arq.size > 15 * 1048576) throw new Error('Arquivo maior que 15 MB. Reduza o PDF antes de enviar.');
    const r = await fetch('/api/discipulado/arquivos?nome=' + encodeURIComponent(arq.name), {
      method: 'POST',
      headers: { 'Content-Type': arq.type || 'application/octet-stream', Authorization: 'Bearer ' + localToken() },
      body: arq
    });
    let d = null; try { d = await r.json(); } catch { /* sem corpo */ }
    if (!r.ok) throw new Error(d?.erro || 'Não foi possível enviar o arquivo.');
    return d;
  }

  // Abre um arquivo em nova aba (a aba é aberta antes para o iPhone não bloquear)
  async function abrirArquivo(id) {
    const aba = window.open('', '_blank');
    try {
      const { url } = await api(`/discipulado/arquivos/${id}/link`);
      if (aba) aba.location = url; else location.href = url;
    } catch (e) { aba?.close(); aviso(e.message, true); }
  }

  function localToken(v) {
    try {
      if (v === null) return localStorage.removeItem('ide_token');
      if (v) return localStorage.setItem('ide_token', v);
      return localStorage.getItem('ide_token');
    } catch { return window.__ideToken = v === undefined ? window.__ideToken : v; }
  }

  function aviso(msg, erro = false) {
    const el = document.createElement('div');
    el.className = 'aviso' + (erro ? ' erro' : '');
    el.setAttribute('role', 'status');
    el.textContent = msg;
    document.body.appendChild(el);
    setTimeout(() => el.remove(), 3200);
  }

  // Reduz a imagem no navegador antes de enviar (logo e fotos)
  function reduzirImagem(arquivo, max = 320) {
    return new Promise((ok, falha) => {
      const leitor = new FileReader();
      leitor.onload = () => {
        const img = new Image();
        img.onload = () => {
          const k = Math.min(1, max / Math.max(img.width, img.height));
          const c = document.createElement('canvas');
          c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
          c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
          ok(c.toDataURL('image/jpeg', 0.85));
        };
        img.onerror = falha;
        img.src = leitor.result;
      };
      leitor.onerror = falha;
      leitor.readAsDataURL(arquivo);
    });
  }

  // CPF: formata enquanto digita (000.000.000-00)
  function formatarCpf(v) {
    const d = String(v).replace(/\D/g, '').slice(0, 11);
    return d.replace(/^(\d{3})(\d)/, '$1.$2').replace(/^(\d{3})\.(\d{3})(\d)/, '$1.$2.$3').replace(/\.(\d{3})(\d{1,2})$/, '.$1-$2');
  }
  function ligarCpf(input, soSeNumero = false) {
    input.addEventListener('input', () => {
      if (soSeNumero && /[^\d.\-\s]/.test(input.value)) return; // e-mail: não formata
      const fim = input.selectionEnd === input.value.length;
      input.value = formatarCpf(input.value);
      if (fim) input.setSelectionRange(input.value.length, input.value.length);
    });
  }

  // Primeiro acesso com senha provisória: não deixa usar o app antes de criar a própria senha
  let trocandoSenha = false;
  function trocarSenhaObrigatoria() {
    if (trocandoSenha) return;
    trocandoSenha = true;
    abrirModal('Crie a sua senha',
      `<p>Você entrou com uma <strong>senha provisória</strong>. Para continuar, crie a sua senha pessoal.</p>
       <form class="form" id="f-troca" novalidate>
         ${campoHtml({ nome: 'senha_nova', rotulo: 'Nova senha', tipo: 'password', obrigatorio: true, auto: 'new-password' })}
         ${campoHtml({ nome: 'senha_conf', rotulo: 'Repita a nova senha', tipo: 'password', obrigatorio: true, auto: 'new-password', exemplo: 'A mesma senha de cima' })}
         <p class="erro-form" id="e-troca" hidden></p>
       </form>`,
      '<button class="botao sec" id="troca-sair" type="button">Sair</button><button class="botao" type="submit" form="f-troca">Salvar e entrar</button>');
    modal.querySelector('[data-fechar]')?.remove();
    modal.addEventListener('cancel', (e) => e.preventDefault());
    $('#troca-sair', modal).onclick = () => { trocandoSenha = false; modal.close(); sair(); };
    $('#f-troca', modal).onsubmit = async (e) => {
      e.preventDefault();
      const f = e.target, erro = $('#e-troca', modal);
      const erroMsg = (m) => { erro.textContent = m; erro.hidden = false; };
      if (f.senha_nova.value.length < 6) return erroMsg('A senha precisa ter ao menos 6 caracteres.');
      if (f.senha_nova.value !== f.senha_conf.value) return erroMsg('As duas senhas não são iguais.');
      try {
        await api('/auth/me', { metodo: 'PUT', corpo: { senha_nova: f.senha_nova.value } });
        trocandoSenha = false; modal.close(); aviso('Senha criada. Bem-vindo ao IDE+!');
        await carregarEu(); $('#tela-login').hidden = true; $('#tela-app').hidden = false; rota();
      } catch (err) { erroMsg(err.message); }
    };
  }

  // ================= Modal e formulários =================
  const modal = $('#modal');

  function abrirModal(titulo, corpoHtml, rodapeHtml) {
    modal.innerHTML = `
      <div class="modal-cab"><h2>${h(titulo)}</h2>
        <button class="botao icone" data-fechar aria-label="Fechar"><svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2"><path d="M6 6l12 12M18 6L6 18"/></svg></button></div>
      <div class="modal-corpo">${corpoHtml}</div>
      ${rodapeHtml ? `<div class="modal-rodape">${rodapeHtml}</div>` : ''}`;
    modal.querySelectorAll('[data-fechar]').forEach((b) => (b.onclick = () => modal.close()));
    if (!modal.open) modal.showModal();
    return modal;
  }

  // Exemplo que aparece dentro do campo e some quando a pessoa digita
  const EXEMPLOS = {
    email: 'nome@email.com', admin_email: 'pastor@email.com',
    senha: 'Mínimo de 6 caracteres', admin_senha: 'Mínimo de 6 caracteres', senha_atual: 'Sua senha de hoje', senha_nova: 'Mínimo de 6 caracteres',
    telefone: '(81) 99999-0000', contato_telefone: '(81) 99999-0000',
    cpf: '123.456.789-09', estado: 'Pernambuco', pais: 'Brasil',
    bairro: 'Centro', endereco: 'Rua das Flores', numero: '120',
    observacao: 'Veio com a esposa; prefere visita à noite',
    admin_nome: 'Pr. José da Silva', contato_nome: 'Pr. José da Silva',
    preco_mensal: '49,90', max_congregacoes: '20', valor: '49,90',
    confirmar: 'EXCLUIR'
  };
  const EXEMPLO_TIPO = {
    COMO_CHEGOU: 'Culto evangelístico', TIPO_TRABALHO: 'Evangelismo de rua',
    TIPO_EVENTO: 'Culto de jovens', TIPO_VISITA: 'Visita no lar'
  };
  const exemploDe = (c) => {
    const ex = c.exemplo ?? EXEMPLOS[c.nome];
    return ex ? ` placeholder="Ex.: ${h(ex)}"` : '';
  };

  function campoHtml(c, v) {
    const val = v ?? c.padrao ?? '';
    const rot = h(c.rotulo) + (c.obrigatorio ? ' <span class="obrig" aria-label="obrigatório">*</span>' : '');
    const cls = c.inteira ? ' inteira' : '';
    const req = c.obrigatorio ? ' required' : '';
    const ajuda = c.ajuda ? `<span class="ajuda">${h(c.ajuda)}</span>` : '';
    switch (c.tipo) {
      case 'select':
        return `<label class="campo${cls}"><span>${rot}</span><select name="${c.nome}"${req}>
          ${c.vazio !== false ? `<option value="">${h(c.vazio || 'Selecione')}</option>` : ''}
          ${(c.opcoes || []).map(([k, t]) => `<option value="${h(k)}"${String(k) === String(val) ? ' selected' : ''}>${h(t)}</option>`).join('')}
        </select>${ajuda}</label>`;
      case 'multiselect':
        return `<fieldset class="campo inteira selecao-equipe"><legend>${rot}</legend>
          ${(c.opcoes || []).map(([k,t]) => `<label class="check"><input type="checkbox" name="${c.nome}" value="${h(k)}"${(Array.isArray(val) ? val : []).map(String).includes(String(k)) ? ' checked' : ''}><span>${h(t)}</span></label>`).join('') || '<p class="ajuda">Nenhuma opção disponível nesta cidade.</p>'}
          ${ajuda}</fieldset>`;
      case 'checkbox':
        return `<label class="check${cls} inteira"><input type="checkbox" name="${c.nome}"${val ? ' checked' : ''}><span>${h(c.rotulo)}${ajuda ? '<br>' + ajuda : ''}</span></label>`;
      case 'textarea':
        return `<label class="campo inteira"><span>${rot}</span><textarea name="${c.nome}"${exemploDe(c)}>${h(val)}</textarea>${ajuda}</label>`;
      case 'imagem':
        return `<div class="campo inteira"><span>${rot}</span><div class="foto-campo">
          ${val ? `<img src="${h(val)}" alt="">` : '<span class="sem-foto">Sem imagem</span>'}
          <label class="botao sec p">${val ? 'Trocar imagem' : 'Escolher imagem'}<input type="file" accept="image/*" data-imagem="${c.nome}"></label>
          <input type="hidden" name="${c.nome}" value="${h(val)}">
          ${val ? `<button type="button" class="botao sec p" data-limpar="${c.nome}">Remover</button>` : ''}
        </div>${ajuda}</div>`;
      case 'arquivo':
        return `<div class="campo inteira"><span>${rot}</span><div class="foto-campo">
          <span class="sem-foto" data-nome-arquivo="${c.nome}">${h(c.nomeAtual || (val ? 'Arquivo enviado' : 'Nenhum arquivo'))}</span>
          <label class="botao sec p">${val ? 'Trocar' : 'Escolher arquivo'}<input type="file" accept="${h(c.aceita || '*/*')}" data-arquivo="${c.nome}"></label>
          <input type="hidden" name="${c.nome}" value="${h(val)}">
          ${val ? `<button type="button" class="botao sec p" data-limpar-arquivo="${c.nome}">Remover</button>` : ''}
        </div>${ajuda}</div>`;
      default:
        return `<label class="campo${cls}"><span>${rot}</span><input name="${c.nome}" type="${c.tipo || 'text'}" value="${h(val)}"${req}${exemploDe(c)}
          ${c.tipo === 'number' ? ' step="any" inputmode="decimal"' : ''}${c.auto ? ` autocomplete="${c.auto}"` : ''}>${ajuda}</label>`;
    }
  }

  // Abre um formulário e resolve com os valores (ou null se fechar)
  function formulario(titulo, campos, valores = {}, { salvar = 'Salvar', aoSalvar, aoAbrir } = {}) {
    return new Promise((resolver) => {
      abrirModal(titulo,
        `<form class="form cols" id="f-modal" novalidate>${campos.map((c) => campoHtml(c, valores[c.nome])).join('')}
         <p class="erro-form inteira" id="f-erro" hidden></p></form>`,
        `<button class="botao sec" type="button" data-fechar>Cancelar</button><button class="botao" type="submit" form="f-modal">${h(salvar)}</button>`);
      const f = $('#f-modal', modal);
      let concluido = false;

      f.querySelectorAll('[data-imagem]').forEach((inp) => {
        inp.onchange = async () => {
          if (!inp.files[0]) return;
          const url = await reduzirImagem(inp.files[0]);
          f.elements[inp.dataset.imagem].value = url;
          const alvo = inp.closest('.foto-campo').querySelector('img, .sem-foto');
          const img = document.createElement('img'); img.src = url; img.alt = '';
          alvo.replaceWith(img);
        };
      });
      f.querySelectorAll('[data-limpar]').forEach((b) => (b.onclick = () => {
        f.elements[b.dataset.limpar].value = '';
        b.closest('.foto-campo').querySelector('img')?.replaceWith(Object.assign(document.createElement('span'), { className: 'sem-foto', textContent: 'Sem imagem' }));
        b.remove();
      }));

      f.querySelectorAll('[data-arquivo]').forEach((inp) => {
        inp.onchange = async () => {
          const arq = inp.files[0]; if (!arq) return;
          const rotulo = f.querySelector(`[data-nome-arquivo="${inp.dataset.arquivo}"]`);
          const btn = modal.querySelector('button[type=submit]');
          rotulo.textContent = 'Enviando…'; btn.disabled = true;
          try {
            const r = await enviarArquivo(arq);
            f.elements[inp.dataset.arquivo].value = r.id;
            rotulo.textContent = `${r.nome} (${(r.tamanho / 1048576).toFixed(1)} MB)`;
          } catch (e) { rotulo.textContent = 'Nenhum arquivo'; mostrarErro(e.message); }
          finally { btn.disabled = false; inp.value = ''; }
        };
      });
      f.querySelectorAll('[data-limpar-arquivo]').forEach((b) => (b.onclick = () => {
        f.elements[b.dataset.limparArquivo].value = '';
        f.querySelector(`[data-nome-arquivo="${b.dataset.limparArquivo}"]`).textContent = 'Nenhum arquivo';
        b.remove();
      }));

      f.querySelectorAll('input[name=cpf]').forEach((i) => { i.inputMode = 'numeric'; i.value = i.value ? formatarCpf(i.value) : ''; ligarCpf(i); });
      if (aoAbrir) aoAbrir(f);

      f.onsubmit = async (e) => {
        e.preventDefault();
        const dados = {};
        for (const c of campos) {
          const el = f.elements[c.nome];
          if (!el) continue;
          dados[c.nome] = c.tipo === 'multiselect' ? [...f.querySelectorAll(`input[name="${c.nome}"]:checked`)].map(i => i.value)
            : c.tipo === 'checkbox' ? el.checked : el.value.trim();
          if (c.obrigatorio && !dados[c.nome] && c.tipo !== 'checkbox') { mostrarErro(`Preencha o campo obrigatório: ${c.rotulo}.`); el.focus(); el.scrollIntoView({ block: 'center' }); return; }
        }
        const btn = modal.querySelector('button[type=submit]');
        btn.disabled = true;
        btn.textContent = 'Executando…';
        try {
          if (aoSalvar) await aoSalvar(dados);
          concluido = true; modal.close(); resolver(dados);
        } catch (err) { mostrarErro(err.message); } finally { btn.disabled = false; btn.textContent = salvar; }
      };
      function mostrarErro(m) { const p = $('#f-erro', modal); p.textContent = m; p.hidden = false; }
      modal.addEventListener('close', () => { if (!concluido) resolver(null); }, { once: true });
    });
  }

  function confirmar(titulo, texto, { botao = 'Excluir', perigo = true } = {}) {
    return new Promise((ok) => {
      abrirModal(titulo, `<p>${h(texto)}</p>`,
        `<button class="botao sec" data-fechar>Cancelar</button><button class="botao${perigo ? ' perigo' : ''}" id="sim">${h(botao)}</button>`);
      let r = false;
      $('#sim', modal).onclick = () => { r = true; modal.close(); };
      modal.addEventListener('close', () => ok(r), { once: true });
    });
  }

  async function excluir(caminho, nome, depois) {
    if (!(await confirmar('Excluir', `Excluir "${nome}"? Esta ação não pode ser desfeita.`))) return;
    try {
      await api(caminho, { metodo: 'DELETE' });
      aviso('Excluído.'); depois();
    } catch (e) {
      if (e.precisa_confirmar && (await confirmar('Confirmar exclusão', e.message, { botao: 'Excluir tudo' }))) {
        await api(caminho, { metodo: 'DELETE', corpo: { confirmar: true } }); aviso('Excluído.'); depois();
      } else if (!e.precisa_confirmar) aviso(e.message, true);
    }
  }

  const ICO = {
    inicio: '<path d="M3 11l9-7 9 7v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/>',
    estrutura: '<rect x="9" y="2.5" width="6" height="5" rx="1"/><path d="M12 7.5v4M5 16.5v-5h14v5"/><rect x="2.5" y="16.5" width="5" height="5" rx="1"/><rect x="9.5" y="16.5" width="5" height="5" rx="1"/><rect x="16.5" y="16.5" width="5" height="5" rx="1"/><path d="M12 11.5v5"/>',
    usuarios: '<circle cx="9" cy="8" r="3.5"/><path d="M2 20c0-3.5 3-5.5 7-5.5s7 2 7 5.5M16 4.5a3.5 3.5 0 0 1 0 7M18 14.8c2.4.6 4 2.3 4 5.2"/>',
    cargos: '<path d="M12 3l8 4v5c0 5-3.5 8-8 9-4.5-1-8-4-8-9V7z"/><path d="M9 12l2 2 4-4"/>',
    pessoas: '<circle cx="12" cy="7" r="4"/><path d="M5 21v-1a7 7 0 0 1 14 0v1"/>',
    config: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/>',
    clientes: '<path d="M3 21V8l9-5 9 5v13"/><path d="M9 21v-6h6v6"/>',
    planos: '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 10h18M8 15h3"/>',
    guia: '<path d="M9 11l3 3 8-8"/><path d="M20 12v7a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h9"/>',
    discipulado: '<path d="M4 4.5A1.5 1.5 0 0 1 5.5 3H20v15H5.5A1.5 1.5 0 0 0 4 19.5z"/><path d="M4 19.5A1.5 1.5 0 0 0 5.5 21H20v-3"/><path d="M12 7v6M9 10h6"/>',
    campanhas: '<path d="M4 10v4l12 5V5zM16 10h4v4h-4M6 15l2 6h3l-2-5"/>',
    acompanhamento: '<path d="M9 11l3 3 8-8M20 12v7H4V5h10"/>',
    'minhas-aulas': '<path d="M4 4h16v16H4zM8 8h8M8 12h8M8 16h5"/>',
    receber: '<path d="M12 2v20M17 6.5C17 4.6 14.8 3.5 12 3.5S7 4.6 7 6.5 9 9.5 12 10s5 1.5 5 3.5-2.2 3.5-5 3.5-5-1.1-5-3"/>'
  };
  const ico = (n) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${ICO[n]}</svg>`;

  // ================= Menu por nível =================
  function menuDoNivel(n) {
    if (n === 0) return [['inicio', 'Início', 'inicio'], ['clientes', 'Clientes', 'clientes'], ['planos', 'Planos', 'planos'], ['recebiveis', 'Recebíveis', 'receber']];
    const m = [['inicio', 'Início', 'inicio']];
    if (n === 1) { m.push(['estrutura', 'Estrutura', 'estrutura']); m.push(['cadastro-geral', 'Cadastro Geral da Denominação', 'usuarios']); }
    if (n === 2) m.push(['estrutura', 'Congregações', 'estrutura']);
    if (n <= 3) m.push(['usuarios', n === 3 ? 'Minha equipe' : 'Usuários', 'usuarios']);
    if (n <= 2) m.push(['cargos', 'Cargos e permissões', 'cargos']);
    m.push(['pessoas', 'Pessoas', 'pessoas']);
    m.push(['campanhas', n === 4 ? 'Minhas Campanhas' : 'Campanhas', 'campanhas']);
    m.push(['acompanhamento', n === 4 ? 'Minhas Pessoas' : 'Acompanhamento', 'acompanhamento']);
    if (n <= 3) m.push(['discipulado', 'Discipulado', 'discipulado']);
    if (n >= 1 && n <= 4) m.push(['minhas-aulas', n === 4 ? 'Minhas Aulas' : 'Turmas e batismo', 'minhas-aulas']);
    if (n <= 2) m.push(['configuracoes', 'Configurações', 'config']);
    if (n <= 3) m.push(['guia', 'Guia de início', 'guia']);
    return m;
  }

  const VISTAS = {};
  function rota() {
    const r = (location.hash || '#inicio').slice(1);
    const permitidas = menuDoNivel(eu.nivel).map((m) => m[0]).concat('perfil', ...(eu.nivel >= 1 && eu.nivel <= 3 ? ['guia'] : []));
    const alvo = permitidas.includes(r) ? r : 'inicio';
    document.querySelectorAll('.menu a').forEach((a) => a.classList.toggle('ativo', a.dataset.rota === alvo));
    fecharMenu();
    const c = $('#conteudo');
    c.innerHTML = '<p class="vazio">Carregando…</p>';
    Promise.resolve(VISTAS[alvo](c)).catch((e) => { c.innerHTML = `<div class="painel vazio">${h(e.message)}</div>`; });
    window.scrollTo(0, 0);
  }

  function fecharMenu() { $('#lateral').classList.remove('aberta'); $('#veu').hidden = true; }

  // ================= Início =================
  VISTAS.inicio = async (c) => {
    if (eu.nivel === 0) return inicioFornecedor(c);
    const [r, g] = await Promise.all([api('/painel/resumo'), eu.nivel <= 3 ? api('/painel/passos') : Promise.resolve(null)]);
    const f = r.funil, e = r.estrutura;
    const max = Math.max(f.convertidos, 1);
    const titulo = eu.nivel === 1 ? 'Fechamento geral' : `Cidade de ${h(eu.cidade || '')}`;
    const pendente = g && g.total && !g.concluido ? `<div style="margin-bottom:16px">${guiaHtml(g, false)}</div>` : '';
    const meses = r.mensal;
    const topo = Math.max(1, ...meses.map((m) => Math.max(m.convertidos, m.batizados, m.afastados)));

    c.innerHTML = `
      <div class="cabecalho"><div><h1>Olá, ${h(primeiroNome(eu.nome))}</h1><p>${titulo}${eu.nivel === 1 ? ' — sede e todas as cidades' : ''}</p></div>
        ${eu.cidade_id && pode('pessoas.cadastrar') ? '<a class="botao" href="#pessoas" id="novo-conv">Cadastrar convertido</a>' : ''}</div>
      ${pendente}
      <div class="grade duas">
        <section class="painel" aria-labelledby="t-funil">
          <h2 id="t-funil">Do novo convertido ao batismo</h2>
          <div class="funil" style="margin-top:14px">
            <div class="etapa e1"><span class="nome">Novos convertidos</span><span class="num">${f.convertidos}</span><div class="barra"><i style="width:${pct(f.convertidos, max)}%"></i></div></div>
            <div class="etapa e2"><span class="nome">Discipulados</span><span class="num">${f.discipulados}</span><div class="barra"><i style="width:${pct(f.discipulados, max)}%"></i></div><span class="taxa">${pct(f.discipulados, f.convertidos)}% dos convertidos chegaram ao discipulado</span></div>
            <div class="etapa e3"><span class="nome">Batizados</span><span class="num">${f.batizados}</span><div class="barra"><i style="width:${pct(f.batizados, max)}%"></i></div><span class="taxa">${pct(f.batizados, f.discipulados)}% dos discipulados foram batizados</span></div>
            <div class="etapa e4"><span class="nome">Afastados</span><span class="num">${f.afastados}</span><div class="barra"><i style="width:${pct(f.afastados, max)}%"></i></div>
              <span class="taxa">${pct(f.afastados, f.convertidos)}% dos convertidos se afastaram${f.afastados ? ` — ${[
                f.afastados_convertidos ? f.afastados_convertidos + ' antes do discipulado' : '',
                f.afastados_discipulado ? f.afastados_discipulado + ' durante o discipulado' : '',
                f.afastados_batizados ? f.afastados_batizados + ' já batizado(s)' : ''].filter(Boolean).join(', ')}` : ''}</span></div>
          </div>
          <p class="ajuda" style="margin:10px 0 0">Discipulados e batizados contam todos que chegaram à etapa, inclusive os que depois se afastaram. Permanecem hoje: <strong>${f.convertidos - f.afastados}</strong>.</p>
        </section>
        <section class="painel" aria-labelledby="t-meses">
          <h2 id="t-meses">Últimos 12 meses</h2>
          <div class="meses">${meses.map((m) => `<div class="m" title="${m.mes}: ${m.convertidos} convertidos, ${m.batizados} batizados, ${m.afastados} afastados">
            <div class="col">
              <i style="height:${pct(m.convertidos, topo)}%"></i><i class="b" style="height:${pct(m.batizados, topo)}%"></i><i class="a" style="height:${pct(m.afastados, topo)}%"></i></div>
            <small>${MESES[Number(m.mes.slice(5)) - 1]}</small></div>`).join('')}</div>
          <div class="legenda"><span>Convertidos</span><span class="b">Batizados</span><span class="a">Afastados</span></div>
        </section>
      </div>
      <div class="numeros" style="margin-top:16px">
        <div><b>${f.convertidos_mes}</b><span>convertidos este mês</span></div>
        <div><b>${f.batizados_mes}</b><span>batismos este mês</span></div>
        <div><b>${f.afastados_mes}</b><span>afastados este mês</span></div>
        <div><b>${e.congregacoes}</b><span>congregações</span></div>
        <div><b>${e.usuarios}</b><span>usuários</span></div>
      </div>
      ${e.aguardando_responsavel && eu.nivel <= 2 ? `<div class="painel" style="margin-top:16px"><span class="etiqueta laranja">${e.aguardando_responsavel} congregação(ões) aguardando responsável</span> <a href="#estrutura">ver</a></div>` : ''}
      ${r.porCidade.length ? `<section class="painel" style="margin-top:16px"><h2>Por cidade</h2><div class="rolagem"><table class="tabela cartoes" style="margin-top:8px">
        <thead><tr><th>Cidade</th><th class="n">Congregações</th><th class="n">Convertidos</th><th class="n">Discipulados</th><th class="n">Batizados</th><th class="n">Afastados</th></tr></thead>
        <tbody>${r.porCidade.map((x) => `<tr><td class="cid">${h(x.nome)}/${h(x.estado)} ${x.is_sede ? '<span class="etiqueta verde">Sede</span>' : ''}</td><td class="n" data-r="Congreg.">${x.congregacoes}</td><td class="n" data-r="Convert.">${x.convertidos}</td><td class="n" data-r="Discip.">${x.discipulados}</td><td class="n" data-r="Batiz.">${x.batizados}</td><td class="n" data-r="Afast.">${x.afastados}</td></tr>`).join('')}
        <tr class="total"><td class="cid"><strong>Total geral</strong></td><td class="n" data-r="Congreg."><strong>${e.congregacoes}</strong></td><td class="n" data-r="Convert."><strong>${f.convertidos}</strong></td><td class="n" data-r="Discip."><strong>${f.discipulados}</strong></td><td class="n" data-r="Batiz."><strong>${f.batizados}</strong></td><td class="n" data-r="Afast."><strong>${f.afastados}</strong></td></tr></tbody></table></div></section>` : ''}`;
    const novo = $('#novo-conv');
    if (novo) novo.onclick = (ev) => { ev.preventDefault(); location.hash = '#pessoas'; setTimeout(() => editarPessoa(null, () => rota()), 50); };
  };

  // ================= Países, estados e cidades (seleção) =================
  const cacheGeo = {};
  const geo = (tipo, param = '') => (cacheGeo[tipo + param] ??= api(`/geo/${tipo}${param}`).catch((e) => { delete cacheGeo[tipo + param]; throw e; }));

  function preencher(sel, itens, vazio, escolhido) {
    sel.innerHTML = `<option value="">${h(vazio)}</option>` + itens.map(([v, t]) =>
      `<option value="${h(v)}"${String(v) === String(escolhido ?? '') ? ' selected' : ''}>${h(t)}</option>`).join('');
  }

  function ligarGeo(f, atual = {}) {
    const selPais = f.elements.geo_pais, selEst = f.elements.geo_estado, selCid = f.elements.geo_cidade_id;
    async function carregarEstados(escolhido) {
      preencher(selEst, [], 'Carregando…'); preencher(selCid, [], 'Escolha o estado primeiro');
      const estados = await geo('estados', '?pais=' + selPais.value);
      preencher(selEst, estados.map((e) => [e.id, e.nome]), estados.length ? 'Selecione o estado' : 'Sem estados cadastrados', escolhido);
      if (escolhido) await carregarCidades(atual.geo_cidade_id);
    }
    // Campo de busca acima da lista de cidades (no iPhone a lista não aceita digitação)
    const busca = document.createElement('input');
    busca.type = 'search'; busca.placeholder = 'Ex.: Campinas — digite para buscar';
    busca.setAttribute('aria-label', 'Buscar cidade'); busca.disabled = true;
    selCid.before(busca);
    let todas = [];
    const semAcento = (t) => t.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
    function filtrar() {
      const q = semAcento(busca.value.trim());
      const lista = q ? todas.filter((c) => semAcento(c.nome).includes(q)) : todas;
      const atualSel = selCid.value;
      preencher(selCid, lista.map((c) => [c.id, c.nome]),
        lista.length ? `Selecione a cidade (${lista.length})` : 'Nenhuma cidade com esse nome', lista.length === 1 ? lista[0].id : atualSel);
    }
    busca.oninput = filtrar;
    async function carregarCidades(escolhido) {
      busca.value = ''; todas = [];
      if (!selEst.value) { busca.disabled = true; return preencher(selCid, [], 'Escolha o estado primeiro'); }
      preencher(selCid, [], 'Carregando cidades…');
      todas = await geo('cidades', '?estado_id=' + selEst.value);
      busca.disabled = false;
      preencher(selCid, todas.map((c) => [c.id, c.nome]), `Selecione a cidade (${todas.length})`, escolhido);
    }
    selPais.onchange = () => carregarEstados();
    selEst.onchange = () => carregarCidades();
    carregarEstados(atual.geo_estado_id).catch((e) => aviso(e.message, true));
  }

  // ================= Primeiros passos =================
  function guiaHtml(g, completo) {
    const bloqueado = (p) => p.depende && !g.passos.find((x) => x.id === p.depende)?.feito;
    return `<section class="painel guia" aria-labelledby="t-guia">
      <div class="cabecalho" style="margin-bottom:6px"><div><h2 id="t-guia">Primeiros passos</h2>
        <p>Siga nesta ordem: cada etapa prepara a seguinte.</p></div>
        <span class="etiqueta ${g.concluido ? 'verde' : ''}">${g.feitos} de ${g.total}</span></div>
      <div class="barra-guia"><i style="width:${pct(g.feitos, g.total)}%"></i></div>
      <ol class="passos">${g.passos.map((p, i) => `
        <li class="${p.feito ? 'feito' : ''}${p.id === g.proximo ? ' proximo' : ''}">
          <span class="marca-passo">${p.feito ? '✓' : i + 1}</span>
          <div class="info"><strong>${h(p.titulo)}${p.opcional ? ' <small class="ajuda">(opcional)</small>' : ''}</strong>
            <small>${h(p.texto)}</small>
            ${!p.feito && bloqueado(p) ? `<small class="ajuda">Depende do passo ${g.passos.findIndex((x) => x.id === p.depende) + 1}.</small>` : ''}</div>
          ${!p.feito && (completo || p.id === g.proximo) ? `<a class="botao p${p.id === g.proximo ? '' : ' sec'}" href="#${p.rota}">Fazer agora</a>` : ''}
        </li>`).join('')}</ol>
      ${!completo ? '<a href="#guia" class="ajuda">Ver o guia completo</a>' : ''}
    </section>`;
  }

  VISTAS.guia = async (c) => {
    const g = await api('/painel/passos');
    c.innerHTML = `<div class="cabecalho"><div><h1>Guia de início</h1><p>A ordem certa para deixar o IDE+ pronto para uso.</p></div></div>
      ${g.total ? guiaHtml(g, true) : '<div class="painel vazio">Não há configurações para o seu nível. Use Pessoas para cadastrar convertidos.</div>'}`;
  };

  // ================= Estrutura (N1: tudo; N2: congregações da sua cidade) =================
  VISTAS.estrutura = async (c) => {
    const [cidades, den, usuarios] = await Promise.all([
      api('/estrutura/cidades'), api('/estrutura/denominacao'),
      eu.nivel <= 2 ? api('/usuarios') : Promise.resolve([])
    ]);
    const pessoasOpc = usuarios.filter((u) => u.ativo).map((u) => [u.id, `${u.nome} — ${NIVEIS[u.nivel]}${u.cargo && u.cargo !== NIVEIS[u.nivel] ? ' (' + u.cargo + ')' : ''}`]);
    // Qualquer usuário da denominação pode ser escolhido como pastor local (presidente, vice, pastores…)
    const pastoresLocais = usuarios.filter((u) => u.ativo).sort((a, b) => a.nivel - b.nivel || a.nome.localeCompare(b.nome))
      .map((u) => [u.id, `${u.nome} — ${u.cargo && u.cargo !== NIVEIS[u.nivel] ? u.cargo : NIVEIS[u.nivel]}`]);
    const n1 = eu.nivel === 1;
    const totalCong = cidades.reduce((s, x) => s + x.congregacoes.length, 0);

    c.innerHTML = `
      <div class="cabecalho"><div><h1>${n1 ? 'Estrutura' : 'Congregações'}</h1>
        <p>${n1 ? 'Denominação, cidades e congregações num só lugar.' : 'As congregações são cadastradas pelo Nível 1. Aqui você define os dirigentes.'}</p></div>
        ${n1 ? '<button class="botao" id="nova-cidade">Nova cidade</button>' : ''}</div>
      ${n1 ? `<section class="painel" style="display:flex;align-items:center;gap:14px;margin-bottom:16px">
        ${den.logo ? `<img src="${h(den.logo)}" alt="" style="width:64px;height:64px;border-radius:12px;object-fit:cover">` : '<div class="logo" style="width:64px;height:64px;border-radius:12px;background:var(--fundo);display:grid;place-items:center;color:var(--suave);font-size:.75rem">Logo</div>'}
        <div style="flex:1;min-width:0"><h2>${h(den.nome)}</h2><small class="ajuda">Plano ${h(den.plano || '—')} · ${totalCong}${den.max_congregacoes ? ' de ' + den.max_congregacoes : ''} congregações</small></div>
        <button class="botao sec p" id="editar-den">Alterar</button></section>` : ''}
      <div id="arvore"></div>`;

    const arv = $('#arvore');
    if (!cidades.length) {
      arv.innerHTML = n1 ? `<div class="painel vazio"><p>Nenhuma cidade ainda. Comece pela cidade da igreja sede.</p><button class="botao" id="primeira">Cadastrar cidade sede</button></div>`
        : '<div class="painel vazio">Sua cidade ainda não foi configurada pelo Nível 1.</div>';
      $('#primeira')?.addEventListener('click', () => editarCidade({ is_sede: true }));
    } else {
      arv.innerHTML = cidades.map((ci) => `
        <article class="cidade">
          <header>
            <div class="info"><h3>${h(ci.nome)} <small>${h(ci.estado)}${ci.pais !== 'Brasil' ? ' · ' + h(ci.pais) : ''}</small> ${ci.is_sede ? '<span class="etiqueta verde">Sede</span>' : ''}</h3>
              <small>${ci.responsavel_nome ? 'Pastor local: ' + h(ci.responsavel_nome) + (ci.responsavel_todas ? ' (responsável por todas)' : '') : 'Sem pastor local'}</small></div>
            ${n1 ? `<div class="acoes"><button class="botao sec p" data-ed-cid="${ci.id}">Alterar</button><button class="botao sec p" data-ex-cid="${ci.id}">Excluir</button></div>` : ''}
          </header>
          <ul class="congs">${ci.congregacoes.map((g) => `
            <li class="${g.aguardando ? 'aguardando' : ''}">
              <div class="info"><strong>${h(g.nome)}</strong> ${g.is_sede ? '<span class="etiqueta">Sede</span>' : ''}
                <br><small>${[
                  g.aguardando ? '<span class="etiqueta laranja">Aguardando responsável</span>' : 'Responsável: ' + h(g.responsavel_efetivo),
                  g.dirigente_nome ? 'Dirigente: ' + h(g.dirigente_nome) : '',
                  g.pessoas + ' pessoa(s)'
                ].filter(Boolean).join(' · ')}</small></div>
              <div class="acoes">
                <button class="botao sec p" data-ed-cong="${g.id}">${n1 ? 'Alterar' : 'Dirigente'}</button>
                ${n1 ? `<button class="botao sec p" data-ex-cong="${g.id}">Excluir</button>` : ''}</div>
            </li>`).join('') || '<li><small class="ajuda">Nenhuma congregação nesta cidade.</small></li>'}
          </ul>
          ${n1 ? `<div class="add-cong"><button class="botao sec p" data-nova-cong="${ci.id}">Adicionar congregação</button></div>` : ''}
        </article>`).join('');
    }

    const acharCid = (id) => cidades.find((x) => String(x.id) === String(id));
    const acharCong = (id) => cidades.flatMap((x) => x.congregacoes).find((g) => String(g.id) === String(id));

    async function editarCidade(ci = {}) {
      const paises = await geo('paises');
      const r = await formulario(ci.id ? 'Alterar cidade' : 'Nova cidade', [
        { nome: 'geo_pais', rotulo: 'País', tipo: 'select', opcoes: paises.map((p) => [p.codigo, p.nome]), vazio: false },
        { nome: 'geo_estado', rotulo: 'Estado', tipo: 'select', opcoes: [], vazio: 'Carregando…', obrigatorio: true },
        { nome: 'geo_cidade_id', rotulo: 'Cidade', tipo: 'select', opcoes: [], vazio: 'Escolha o estado primeiro', obrigatorio: true, inteira: true,
          ajuda: 'Digite no campo de busca para encontrar a cidade mais rápido.' },
        { nome: 'responsavel_id', rotulo: 'Pastor local (responsável)', tipo: 'select', opcoes: pastoresLocais, vazio: 'Sem responsável por enquanto',
          ajuda: 'Aparecem todos os usuários cadastrados (presidente, vice-presidente, pastores…). Na cidade sede, se ninguém for escolhido, o Pastor Presidente fica como pastor local.' },
        { nome: 'responsavel_todas', rotulo: 'Responsável por todas as congregações da cidade', tipo: 'checkbox',
          ajuda: 'Se não marcar, cada congregação fica em laranja até ganhar o seu próprio responsável.' },
        { nome: 'is_sede', rotulo: 'Esta é a cidade da igreja sede', tipo: 'checkbox' }
      ], { ...ci, geo_pais: ci.geo_pais || 'BR' }, {
        aoAbrir: (f) => ligarGeo(f, ci),
        aoSalvar: (d) => api(ci.id ? '/estrutura/cidades/' + ci.id : '/estrutura/cidades', {
          metodo: ci.id ? 'PUT' : 'POST',
          corpo: { geo_cidade_id: Number(d.geo_cidade_id), responsavel_id: d.responsavel_id, responsavel_todas: d.responsavel_todas, is_sede: d.is_sede }
        })
      });
      if (r) { aviso('Cidade salva.'); await carregarEu(); rota(); }
    }

    // Primeira congregação da cidade sede: já sugere "sede" com o Pastor Presidente como responsável
    function novaSede(g, cidadeId) {
      if (g.id) return g;
      const ci = acharCid(cidadeId);
      if (!ci?.is_sede || ci.congregacoes.length) return { cidade_id: cidadeId };
      const presidente = usuarios.find((u) => u.nivel === 1 && String(u.id) === String(eu.id)) || usuarios.find((u) => u.nivel === 1);
      return { cidade_id: cidadeId, is_sede: true, nome: 'Sede', responsavel_id: presidente?.id };
    }

    async function editarCong(g = {}, cidadeId) {
      if (!n1) {
        const r = await formulario(`Dirigente — ${g.nome}`, [
          { nome: 'dirigente_id', rotulo: 'Dirigente da congregação', tipo: 'select', opcoes: pessoasOpc, vazio: 'Sem dirigente' }
        ], g, { aoSalvar: (d) => api('/estrutura/congregacoes/' + g.id, { metodo: 'PUT', corpo: d }) });
        if (r) { aviso('Dirigente salvo.'); rota(); }
        return;
      }
      const r = await formulario(g.id ? 'Alterar congregação' : 'Nova congregação', [
        { nome: 'nome', rotulo: 'Nome da congregação', exemplo: 'Congregação Vila Nova', obrigatorio: true, inteira: true },
        { nome: 'cidade_id', rotulo: 'Cidade', tipo: 'select', opcoes: cidades.map((x) => [x.id, `${x.nome}/${x.estado}`]), vazio: false, obrigatorio: true },
        { nome: 'bairro', rotulo: 'Bairro' },
        { nome: 'endereco', rotulo: 'Endereço', inteira: true },
        { nome: 'responsavel_id', rotulo: 'Responsável da congregação', tipo: 'select', opcoes: pessoasOpc, vazio: 'Usar o pastor da cidade / aguardar' },
        { nome: 'dirigente_id', rotulo: 'Dirigente', tipo: 'select', opcoes: pessoasOpc, vazio: 'Sem dirigente' },
        { nome: 'is_sede', rotulo: 'Congregação sede', tipo: 'checkbox' }
      ], novaSede(g, cidadeId), {
        aoSalvar: (d) => api(g.id ? '/estrutura/congregacoes/' + g.id : '/estrutura/congregacoes', { metodo: g.id ? 'PUT' : 'POST', corpo: d })
      });
      if (r) { aviso('Congregação salva.'); rota(); }
    }

    $('#nova-cidade')?.addEventListener('click', () => editarCidade({ is_sede: !cidades.length }));
    $('#editar-den')?.addEventListener('click', async () => {
      const r = await formulario('Denominação', [
        { nome: 'nome', rotulo: 'Nome da denominação', exemplo: 'Assembleia de Deus Ministério Missão', obrigatorio: true, inteira: true },
        { nome: 'logo', rotulo: 'Logotipo', tipo: 'imagem', ajuda: 'Aparece no topo do app para todos os níveis.' }
      ], den, { aoSalvar: (d) => api('/estrutura/denominacao', { metodo: 'PUT', corpo: d }) });
      if (r) { aviso('Denominação salva.'); await carregarEu(); rota(); }
    });
    arv.onclick = (ev) => {
      const b = ev.target.closest('button'); if (!b) return;
      if (b.dataset.edCid) editarCidade(acharCid(b.dataset.edCid));
      if (b.dataset.exCid) excluir('/estrutura/cidades/' + b.dataset.exCid, acharCid(b.dataset.exCid).nome, async () => { await carregarEu(); rota(); });
      if (b.dataset.novaCong) editarCong({}, b.dataset.novaCong);
      if (b.dataset.edCong) editarCong(acharCong(b.dataset.edCong));
      if (b.dataset.exCong) excluir('/estrutura/congregacoes/' + b.dataset.exCong, acharCong(b.dataset.exCong).nome, rota);
    };
  };

  VISTAS['cadastro-geral'] = async (c) => {
    const lista = await api('/usuarios/cadastro-geral');
    const campos = [['nome','Nome'],['cargo','Cargo'],['nivel','Nível'],['nascimento','Nascimento'],['idade','Idade'],['telefone','Telefone'],['email','E-mail'],['pais','País'],['estado','Estado'],['cidade','Cidade'],['congregacoes','Congregações vinculadas'],['denominacao','Denominação'],['cadastrado_por','Cadastrado por'],['criado_em','Cadastro'],['ativo','Situação'],['id','Código'],['fora_do_brasil','Mora fora do Brasil']];
    const valor = (u,k) => k === 'nivel' ? (NIVEIS[u.nivel] || ('Nível '+u.nivel)) : k === 'ativo' ? (u.ativo?'Ativo':'Inativo') : k === 'fora_do_brasil' ? (u[k]?'Sim':'Não') : ['nascimento','criado_em'].includes(k) ? dataBR(u[k]) : (u[k] ?? '');
    const op = (k) => [...new Set(lista.map(u => String(u[k] ?? '')).filter(Boolean))].sort((a,b)=>a.localeCompare(b,'pt-BR')).map(v => '<option value="'+h(v)+'">'+h(k==='nivel'?(NIVEIS[v]||v):v)+'</option>').join('');
    c.innerHTML = '<div class="cabecalho"><div><h1>Cadastro Geral da Denominação</h1><p>Todos os usuários vinculados à sua denominação.</p></div><button class="botao sec" id="cg-gerenciar">Gerenciar usuários</button></div>'
      + '<section class="painel"><div class="form"><label class="campo inteira"><span>Pesquisar</span><input id="cg-busca" placeholder="Nome, telefone, e-mail, cidade…"></label>'
      + [['nivel','Nível'],['cargo','Cargo'],['pais','País'],['estado','Estado'],['cidade','Cidade']].map(([k,l])=>'<label class="campo"><span>'+l+'</span><select id="cg-'+k+'"><option value="">Todos</option>'+op(k)+'</select></label>').join('')
      + '<label class="campo"><span>Situação</span><select id="cg-ativo"><option value="">Todos</option><option value="true">Ativos</option><option value="false">Inativos</option></select></label><label class="campo"><span>Aniversariantes</span><select id="cg-aniv"><option value="">Todos</option><option value="dia">Hoje</option><option value="semana">Próximos 7 dias</option><option value="mes">Neste mês</option></select></label></div>'
      + '<p id="cg-total" aria-live="polite"></p><button class="botao sec p" id="cg-csv">Exportar CSV (Excel)</button> <button class="botao sec p" id="cg-print">Imprimir / PDF</button><div id="cg-lista"></div></section>';
    const norm = s => String(s??'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
    function aniversario(u,tipo) {
      if (!tipo) return true;
      if (!u.nascimento) return false;
      const hoje = new Date(), partes = u.nascimento.split('-'), mes=Number(partes[1])-1,dia=Number(partes[2]);
      if(tipo==='mes') return hoje.getMonth()===mes;
      if(tipo==='dia') return hoje.getMonth()===mes && hoje.getDate()===dia;
      for(let i=0;i<7;i++){const d=new Date(hoje.getFullYear(),hoje.getMonth(),hoje.getDate()+i);if(d.getMonth()===mes&&d.getDate()===dia)return true;}return false;
    }
    let filtrados=[];
    const colunas = campos.slice(0,11).concat([['ativo','Situação']]);
    const compacto = () => window.matchMedia('(max-width: 700px)').matches;
    function tabela(rows, cols, botoes) {
      return '<table style="width:100%;border-collapse:collapse;font-size:13px"><thead style="position:sticky;top:0;background:var(--painel,#fff)"><tr>'+cols.map(([k,l])=>'<th style="padding:8px;text-align:left">'+h(l)+'</th>').join('')+'</tr></thead><tbody>'+rows.map(u=>'<tr style="border-bottom:1px solid #ddd">'+cols.map(([k])=>'<td style="padding:8px">'+(k==='nome'&&botoes?'<button class="botao sec p" data-ficha="'+h(u.id)+'">'+h(u.nome)+'</button>':h(valor(u,k)||'—'))+'</td>').join('')+'</tr>').join('')+'</tbody></table>';
    }
    function render() {
      const busca=norm($('#cg-busca',c).value);
      filtrados=lista.filter(u=>campos.some(([k])=>norm(valor(u,k)).includes(busca)) && ['nivel','cargo','pais','estado','cidade','ativo'].every(k=>!$('#cg-'+k,c).value||String(u[k])===$('#cg-'+k,c).value)&&aniversario(u,$('#cg-aniv',c).value));
      $('#cg-total',c).textContent=filtrados.length+' de '+lista.length+' usuários · '+filtrados.filter(u=>u.ativo).length+' ativos · '+new Set(filtrados.map(u=>u.cidade_id).filter(Boolean)).size+' cidades';
      $('#cg-lista',c).innerHTML=filtrados.length?(compacto()?'<ul class="lista">'+filtrados.map(u=>'<li><div class="info"><strong>'+h(u.nome)+'</strong><small>'+h([u.cargo,NIVEIS[u.nivel],u.cidade,valor(u,'ativo')].filter(Boolean).join(' · '))+'</small><small>'+h([dataBR(u.nascimento),u.telefone].filter(Boolean).join(' · '))+'</small></div><button class="botao sec p" data-ficha="'+h(u.id)+'">Ficha</button></li>').join('')+'</ul>':'<div style="overflow:auto;max-height:65vh;margin-top:12px">'+tabela(filtrados,colunas,true)+'</div>')+'<p class="ajuda">Abra a ficha para ver todos os dados.</p>':'<p class="vazio">Nenhum usuário encontrado.</p>';
    }
    c.querySelectorAll('input,select').forEach(el=>el.addEventListener('input',render));
    $('#cg-gerenciar',c).onclick=()=>{location.hash='usuarios';};
    $('#cg-lista',c).onclick=ev=>{const b=ev.target.closest('[data-ficha]');if(!b)return;const u=lista.find(x=>String(x.id)===b.dataset.ficha);if(!u)return;abrirModal(u.nome,(u.foto?'<img class="avatar" src="'+h(u.foto)+'" alt="">':'')+'<dl>'+campos.map(([k,l])=>'<dt><strong>'+h(l)+'</strong></dt><dd>'+h(valor(u,k)||'Não informado')+'</dd>').join('')+'</dl>','<button class="botao sec" data-fechar>Fechar</button>');};
    $('#cg-csv',c).onclick=()=>{
      const csv=v=>{let s=String(v??'');if(/^[\s]*[=+@-]/.test(s)||/^[\t\r\n]/.test(s))s="'"+s;return '"'+s.replace(/"/g,'""')+'"';};
      const conteudo='\uFEFF'+[campos.map(x=>csv(x[1])).join(';'),...filtrados.map(u=>campos.map(([k])=>csv(valor(u,k))).join(';'))].join('\r\n');
      const url=URL.createObjectURL(new Blob([conteudo],{type:'text/csv;charset=utf-8'}));const a=document.createElement('a');a.href=url;a.download='usuarios-denominacao.csv';a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);
    };
    $('#cg-print',c).onclick=()=>{const w=window.open('','_blank');if(!w){aviso('Permita abrir a janela de impressão.',true);return;}w.document.write('<!doctype html><html lang="pt-BR"><meta charset="utf-8"><title>Cadastro Geral</title><h1>Cadastro Geral da Denominação</h1><p>'+filtrados.length+' usuários</p>'+tabela(filtrados,colunas,false)+'</html>');w.document.close();w.focus();w.print();};
    render();
  };

  // ================= Usuários (cadastro único com login e senha) =================
  VISTAS.usuarios = async (c) => {
    const [lista, cargos, cidades] = await Promise.all([
      api('/usuarios'), api('/cargos'), eu.nivel === 1 ? api('/estrutura/cidades') : Promise.resolve([])
    ]);
    const niveisPermitidos = [1, 2, 3, 4].filter((n) => eu.nivel === 1 || n > eu.nivel);
    c.innerHTML = `
      <div class="cabecalho"><div><h1>${eu.nivel === 3 ? 'Minha equipe' : 'Usuários'}</h1>
        <p>Cada pessoa tem um único cadastro com login e senha. Nas cidades e congregações você só vincula quem já está aqui.</p></div>
        <button class="botao" id="novo">Novo usuário</button></div>
      <section class="painel">${lista.length ? `<ul class="lista">${lista.map((u) => `
        <li>${u.foto ? `<img class="avatar p" src="${h(u.foto)}" alt="">` : `<span class="avatar p">${iniciais(u.nome)}</span>`}
          <div class="info"><strong>${h(u.nome)}</strong><small>${NIVEIS[u.nivel]}${u.cargo && u.cargo !== NIVEIS[u.nivel] ? ' · ' + h(u.cargo) : ''}${u.cidade ? ' · ' + h(u.cidade) : ''}${u.ativo ? '' : ' · inativo'}</small>
            <small>${u.cpf_mascarado ? 'CPF ' + u.cpf_mascarado : u.email ? h(u.email) : '<span class="etiqueta laranja">sem CPF</span>'}${u.trocar_senha ? ' · <span class="etiqueta">senha provisória</span>' : ''}</small></div>
          <div class="acoes">
            ${u.nivel > 1 && String(u.id) !== String(eu.id) ? `<button class="botao sec p" data-perm="${u.id}">Acessos</button>` : ''}
            <button class="botao sec p" data-ed="${u.id}">Alterar</button>
            ${String(u.id) !== String(eu.id) ? `<button class="botao sec p" data-ex="${u.id}">Excluir</button>` : ''}</div></li>`).join('')}</ul>`
        : '<div class="vazio">Nenhum usuário cadastrado ainda.</div>'}</section>`;

    const achar = (id) => lista.find((u) => String(u.id) === String(id));
    async function editar(u = {}) {
      const campos = [
        { nome: 'nome', rotulo: 'Nome', exemplo: 'Maria da Silva Santos', obrigatorio: true },
        { nome: 'cpf', rotulo: 'CPF (login)', inteira: false,
          ajuda: u.id && u.tem_cpf && !u.cpf ? `Cadastrado: ${u.cpf_mascarado}. Deixe em branco para manter.` : 'Quem mora no Brasil entra no sistema com o CPF.' },
        { nome: 'fora_do_brasil', rotulo: 'Mora fora do Brasil (entra com e-mail em vez do CPF)', tipo: 'checkbox' },
        { nome: 'email', rotulo: 'E-mail', tipo: 'email', auto: 'off', ajuda: 'Obrigatório para o Pastor Presidente e para quem mora fora do Brasil.' },
        { nome: 'senha', rotulo: u.id ? 'Nova senha provisória (deixe em branco para manter)' : 'Senha provisória', tipo: 'text', obrigatorio: !u.id, auto: 'off',
          ajuda: 'Passe esta senha para a pessoa. No primeiro acesso ela cria a própria senha.' },
        { nome: 'telefone', rotulo: 'Telefone', tipo: 'tel' },
        { nome: 'nascimento', rotulo: 'Data de nascimento', tipo: 'date' },
        { nome: 'nivel', rotulo: 'Nível de acesso', tipo: 'select', opcoes: niveisPermitidos.map((n) => [n, `${n} — ${NIVEIS[n]}`]), obrigatorio: true },
        { nome: 'cargo_id', rotulo: 'Cargo', tipo: 'select', opcoes: cargos.filter((k) => k.ativo).map((k) => [k.id, `${k.nome} (nível ${k.nivel})`]), vazio: 'Sem cargo' }
      ];
      if (eu.nivel === 1) campos.push({ nome: 'cidade_id', rotulo: 'Cidade em que atua', tipo: 'select', opcoes: cidades.map((x) => [x.id, `${x.nome}/${x.estado}`]), vazio: 'Nenhuma ainda', ajuda: 'Para o Pastor Local, a cidade também é definida ao vinculá-lo em Estrutura.' });
      campos.push({ nome: 'foto', rotulo: 'Foto', tipo: 'imagem' });
      if (u.id) campos.push({ nome: 'ativo', rotulo: 'Usuário ativo', tipo: 'checkbox' });
      let reaproveitar = null;
      const r = await formulario(u.id ? 'Alterar usuário' : 'Novo usuário', campos,
        u.id ? u : { nivel: niveisPermitidos[eu.nivel === 1 ? 1 : 0], ...u },
        {
          aoAbrir: (f) => {
            if (u.id) return;
            const cpf = f.elements.cpf;
            const area = document.createElement('div');
            area.className = 'campo inteira';
            area.innerHTML = '<button type="button" class="botao sec p">Buscar cadastro pelo CPF</button><span class="ajuda" aria-live="polite"></span>';
            cpf.closest('label').after(area);
            const btn = area.querySelector('button'), msg = area.querySelector('span');
            let seq = 0;
            async function consultar() {
              const valor = cpf.value.replace(/\D/g, '');
              if (valor.length !== 11) return;
              const atual = ++seq;
              btn.disabled = true; msg.textContent = 'Consultando cadastro…';
              try {
                const x = await api('/usuarios/localizar-cpf', { metodo: 'POST', corpo: { cpf: valor } });
                if (atual !== seq || !area.isConnected || !modal.open || cpf.value.replace(/\D/g, '') !== valor) return;
                if (x.encontrado) {
                  msg.textContent = 'Já possui cadastro. Use a conta existente para definir a função.';
                  btn.textContent = 'Aproveitar usuário existente';
                  btn.onclick = () => { if (cpf.value.replace(/\D/g, '') !== valor) return; reaproveitar = x.usuario; modal.close(); };
                } else msg.textContent = x.indisponivel ? 'Cadastro existente fora da sua área de gestão. Solicite ao responsável.' : 'Nenhum usuário com este CPF. Continue o cadastro.';
              } catch (e) { if (atual === seq) msg.textContent = e.message; }
              finally { if (atual === seq) btn.disabled = false; }
            }
            btn.onclick = consultar;
            cpf.addEventListener('input', () => { ++seq; btn.disabled = false; btn.textContent = 'Buscar cadastro pelo CPF'; btn.onclick = consultar; msg.textContent = ''; });
            cpf.addEventListener('blur', consultar);
            if (cpf.value) consultar();
          },
          aoSalvar: async (d) => {
            if (!u.id && d.cpf) {
              const x = await api('/usuarios/localizar-cpf', { metodo: 'POST', corpo: { cpf: d.cpf } });
              if (x.encontrado) {
                reaproveitar = x.usuario;
                return;
              }
              if (x.indisponivel) throw new Error('Este CPF pertence a um usuário fora da sua área de gestão. Solicite ao responsável.');
            }
            try {
              return await api(u.id ? '/usuarios/' + u.id : '/usuarios', { metodo: u.id ? 'PUT' : 'POST', corpo: d });
            } catch (e) {
              if (!u.id && /CPF já está cadastrado/i.test(e.message)) {
                const x = await api('/usuarios/localizar-cpf', { metodo: 'POST', corpo: { cpf: d.cpf } });
                if (x.encontrado) { reaproveitar = x.usuario; return; }
              }
              throw e;
            }
          }
        });
      if (reaproveitar) {
        aviso('Cadastro encontrado. Confira os dados e escolha o cargo e nível antes de salvar.');
        return editar(reaproveitar);
      }
      if (r) { aviso('Usuário salvo.'); rota(); }
    }

    function escolherPessoa() {
      abrirModal('Novo usuário', `
        <div class="form">
          <label class="campo"><span>Buscar pessoa já cadastrada</span><input id="busca-pessoa-usuario" placeholder="Nome, CPF ou telefone" autocomplete="off"></label>
          <p class="ajuda">Selecione uma pessoa para aproveitar seus dados ou cadastre manualmente.</p>
          <div id="resultado-pessoa-usuario" aria-live="polite"></div>
        </div>`,
        '<button class="botao sec" data-fechar>Cancelar</button><button class="botao" id="novo-manual">Cadastro manual</button>');
      const busca = $('#busca-pessoa-usuario', modal), resultado = $('#resultado-pessoa-usuario', modal);
      let seq = 0, timer;
      async function pesquisar() {
        const atual = ++seq;
        resultado.textContent = 'Buscando…';
        try {
          const pessoas = await api('/usuarios/pessoas-existentes?busca=' + encodeURIComponent(busca.value.trim()));
          if (atual !== seq || !resultado.isConnected) return;
          resultado.innerHTML = pessoas.length ? '<ul class="lista">' + pessoas.map(p =>
            '<li><div class="info"><strong>' + h(p.nome) + '</strong><small>' + h([p.cidade, p.telefone, p.tem_usuario ? 'Já possui usuário' : ''].filter(Boolean).join(' · ')) + '</small></div><button type="button" class="botao sec p" data-pessoa="' + h(p.id) + '">Selecionar</button></li>').join('') + '</ul>' : '<p class="ajuda">Nenhuma pessoa encontrada. Você pode cadastrar manualmente.</p>';
        } catch (e) { if (atual === seq) resultado.textContent = e.message; }
      }
      busca.oninput = () => { ++seq; clearTimeout(timer); timer = setTimeout(pesquisar, 300); };
      resultado.onclick = async ev => {
        const b = ev.target.closest('button[data-pessoa]'); if (!b) return;
        b.disabled = true;
        try {
          const p = await api('/usuarios/pessoas-existentes/' + encodeURIComponent(b.dataset.pessoa));
          if (!resultado.isConnected || !modal.open) return;
          if (p.tem_usuario) {
            const existente = achar(p.usuario_id);
            if (!existente) { aviso('Esta pessoa já possui usuário fora da sua área de alteração.', true); return; }
            editar(existente);
          } else {
            editar({ nome: p.nome, cpf: p.cpf, telefone: p.telefone, foto: p.foto, cidade_id: p.cidade_id, nascimento: p.nascimento });
          }
        } catch (e) { aviso(e.message, true); }
        finally { b.disabled = false; }
      };
      $('#novo-manual', modal).onclick = () => editar();
      pesquisar();
    }
    $('#novo').onclick = escolherPessoa;
    c.onclick = (ev) => {
      const b = ev.target.closest('button'); if (!b) return;
      if (b.dataset.ed) editar(achar(b.dataset.ed));
      if (b.dataset.ex) excluir('/usuarios/' + b.dataset.ex, achar(b.dataset.ex).nome, rota);
      if (b.dataset.perm) acessosDoUsuario(achar(b.dataset.perm));
    };
  };

  async function acessosDoUsuario(u) {
    const r = await api(`/usuarios/${u.id}/permissoes`);
    let grupo = '';
    const linhas = r.permissoes.map((p) => {
      const g = p.modulo !== grupo ? `<div class="grupo">${h(p.modulo)}</div>` : '';
      grupo = p.modulo;
      const v = p.individual === true ? 'sim' : p.individual === false ? 'nao' : '';
      return `${g}<div class="perm-linha"><span>${h(p.descricao)}<br><small class="ajuda">Padrão: ${p.padrao ? 'tem acesso' : 'sem acesso'}</small></span>
        <select data-cod="${p.codigo}" aria-label="${h(p.descricao)}">
          <option value=""${v === '' ? ' selected' : ''}>Padrão</option>
          <option value="sim"${v === 'sim' ? ' selected' : ''}>Tem acesso</option>
          <option value="nao"${v === 'nao' ? ' selected' : ''}>Sem acesso</option></select></div>`;
    }).join('');
    abrirModal(`Acessos — ${u.nome}`,
      `<p class="ajuda">O padrão vem do nível e do cargo. Marque aqui só o que for diferente para esta pessoa.</p><div class="perms">${linhas}</div>`,
      '<button class="botao sec" data-fechar>Cancelar</button><button class="botao" id="salvar-perm">Salvar acessos</button>');
    $('#salvar-perm', modal).onclick = async () => {
      const lista = [...modal.querySelectorAll('select[data-cod]')].map((s) => ({ codigo: s.dataset.cod, individual: s.value === 'sim' ? true : s.value === 'nao' ? false : null }));
      try { await api(`/usuarios/${u.id}/permissoes`, { metodo: 'PUT', corpo: { permissoes: lista } }); modal.close(); aviso('Acessos salvos.'); }
      catch (e) { aviso(e.message, true); }
    };
  }

  // ================= Cargos e permissões =================
  VISTAS.cargos = async (c) => {
    const [cargos, perms] = await Promise.all([api('/cargos'), api('/cargos/permissoes')]);
    // Cargo que eu altero e excluo por inteiro (os meus; no Nível 1, todos)
    const meus = (k) => eu.nivel === 1 || (!k.padrao && String(k.cidade_id) === String(eu.cidade_id));
    // Cargo padrão da denominação que eu só posso desativar ou personalizar para a minha cidade
    const ajustavel = (k) => eu.nivel > 1 && k.padrao && k.nivel > eu.nivel;
    const detalhe = (k) => [
      `Nível ${k.nivel} — ${NIVEIS[k.nivel]}`, `${k.permissoes.length} permissão(ões)`, `${k.usuarios} usuário(s)`,
      k.padrao && eu.nivel > 1 ? (k.personalizado ? 'padrão personalizado' : 'padrão da denominação') : '',
      k.ativo ? '' : 'inativo'
    ].filter(Boolean).join(' · ');
    const botoes = (k) => meus(k)
      ? `<div class="acoes"><button class="botao sec p" data-ed="${k.id}">Alterar</button><button class="botao sec p" data-ex="${k.id}">Excluir</button></div>`
      : ajustavel(k)
        ? `<div class="acoes"><button class="botao sec p" data-pe="${k.id}">Permissões</button><button class="botao sec p" data-at="${k.id}">${k.ativo ? 'Desativar' : 'Reativar'}</button></div>`
        : '';
    c.innerHTML = `
      <div class="cabecalho"><div><h1>Cargos e permissões</h1>
        <p>Os nomes dos cargos são seus (ex.: Superintendente). Cada cargo define o que as pessoas dele podem fazer.${eu.nivel > 1 ? ' Os cargos padrão da denominação podem ser desativados ou ter as permissões ajustadas só para a sua cidade.' : ''}</p></div>
        <button class="botao" id="novo">Novo cargo</button></div>
      <section class="painel">${cargos.length ? `<ul class="lista">${cargos.map((k) => `
        <li><div class="info"><strong>${h(k.nome)}</strong><small>${detalhe(k)}</small></div>${botoes(k)}</li>`).join('')}</ul>`
        : '<div class="vazio">Nenhum cargo criado. Crie cargos como “Superintendente de Campanhas” ou “Professor”.</div>'}</section>`;

    const achar = (id) => cargos.find((k) => String(k.id) === String(id));
    const camposPerms = () => perms.map((p) => ({ nome: 'p_' + p.codigo, rotulo: `${p.modulo}: ${p.descricao}`, tipo: 'checkbox' }));
    const marcadas = (d) => perms.filter((p) => d['p_' + p.codigo]).map((p) => p.codigo);

    async function editar(k = { permissoes: [], ativo: true }) {
      const niveis = [1, 2, 3, 4].filter((n) => eu.nivel === 1 || n > eu.nivel);
      const campos = [
        { nome: 'nome', rotulo: 'Nome do cargo', exemplo: 'Superintendente de Campanhas', obrigatorio: true },
        { nome: 'nivel', rotulo: 'Nível', tipo: 'select', opcoes: niveis.map((n) => [n, `${n} — ${NIVEIS[n]}`]), vazio: false },
        ...camposPerms(),
        ...(k.id ? [{ nome: 'ativo', rotulo: 'Cargo ativo', tipo: 'checkbox' }] : [])
      ];
      const valores = { ...k, nivel: k.nivel || niveis[niveis.length > 1 ? 1 : 0] };
      k.permissoes.forEach((cod) => (valores['p_' + cod] = true));
      const r = await formulario(k.id ? 'Alterar cargo' : 'Novo cargo', campos, valores, {
        aoSalvar: (d) => {
          const corpo = { nome: d.nome, nivel: Number(d.nivel), ativo: d.ativo !== false, permissoes: marcadas(d) };
          return api(k.id ? '/cargos/' + k.id : '/cargos', { metodo: k.id ? 'PUT' : 'POST', corpo });
        }
      });
      if (r) { aviso('Cargo salvo.'); rota(); }
    }

    // Cargo padrão: permissões só para esta cidade, com opção de voltar ao padrão
    async function ajustarPermissoes(k) {
      const campos = [
        ...camposPerms(),
        ...(k.personalizado ? [{ nome: 'restaurar', rotulo: 'Voltar às permissões padrão da denominação', tipo: 'checkbox' }] : [])
      ];
      const valores = {};
      k.permissoes.forEach((cod) => (valores['p_' + cod] = true));
      const r = await formulario(`Permissões — ${k.nome}`, campos, valores, {
        aoSalvar: (d) => api('/cargos/' + k.id, { metodo: 'PUT',
          corpo: d.restaurar ? { restaurar: true } : { permissoes: marcadas(d) } })
      });
      if (r) { aviso('Permissões salvas para a sua cidade.'); rota(); }
    }

    async function alternarAtivo(k) {
      const acao = k.ativo ? 'Desativar' : 'Reativar';
      const msg = k.ativo
        ? `Desativar "${k.nome}" na sua cidade? Ele deixa de aparecer para novos usuários. O padrão da denominação não muda.`
        : `Reativar "${k.nome}" na sua cidade?`;
      if (!(await confirmar(acao, msg, { botao: acao, perigo: k.ativo }))) return;
      try { await api('/cargos/' + k.id, { metodo: 'PUT', corpo: { ativo: !k.ativo } }); aviso(k.ativo ? 'Cargo desativado.' : 'Cargo reativado.'); rota(); }
      catch (e) { aviso(e.message, true); }
    }

    $('#novo').onclick = () => editar();
    c.onclick = (ev) => {
      const b = ev.target.closest('button'); if (!b) return;
      if (b.dataset.ed) editar(achar(b.dataset.ed));
      if (b.dataset.ex) excluir('/cargos/' + b.dataset.ex, achar(b.dataset.ex).nome, rota);
      if (b.dataset.pe) ajustarPermissoes(achar(b.dataset.pe));
      if (b.dataset.at) alternarAtivo(achar(b.dataset.at));
    };
  };

  // ================= Pessoas =================
  let filtroStatus = '';
  VISTAS.pessoas = async (c) => {
    c.innerHTML = `
      <div class="cabecalho"><div><h1>Pessoas</h1><p>Convertidos de ${h(eu.cidade || 'sua cidade')}.</p></div>
        ${pode('pessoas.cadastrar') ? '<button class="botao" id="novo">Cadastrar convertido</button>' : ''}</div>
      <div class="filtros"><input type="search" id="busca" placeholder="Buscar por nome, telefone ou CPF" aria-label="Buscar">
        <div class="chips" role="group" aria-label="Filtrar por etapa">
          ${[['', 'Todos'], ['CONVERTIDO', 'Convertidos'], ['DISCIPULADO', 'Em discipulado'], ['BATIZADO', 'Batizados'], ['AFASTADO', 'Afastados']].map(([v, t]) => `<button class="chip${filtroStatus === v ? ' ativo' : ''}" data-st="${v}">${t}</button>`).join('')}
        </div></div>
      <section class="painel" id="lista-p"><p class="vazio">Carregando…</p></section>`;
    let tempo;
    async function carregar() {
      const q = new URLSearchParams({ busca: $('#busca').value, status: filtroStatus });
      const lista = await api('/pessoas?' + q);
      const el = $('#lista-p');
      el.innerHTML = lista.length ? `<ul class="lista">${lista.map((p) => `
        <li>${p.foto ? `<img class="avatar p" src="${h(p.foto)}" alt="">` : `<span class="avatar p" style="background:var(--trigo)">${iniciais(p.nome)}</span>`}
          <div class="info"><strong>${h(p.nome)}</strong><small>${p.congregacao ? h(p.congregacao) + ' · ' : ''}desde ${dataBR(p.data_conversao)}${p.data_batismo ? ' · batizado em ' + dataBR(p.data_batismo) : ''}${p.status === 'AFASTADO' ? ` · afastou-se em ${dataBR(p.data_afastamento)} (estava: ${STATUS[p.etapa_antes_afastar || 'CONVERTIDO'].toLowerCase()})` : ''}</small></div>
          <span class="etiqueta ${p.status}">${STATUS[p.status]}</span>
          <div class="acoes"><button class="botao sec p" data-ficha="${p.id}">Acompanhar</button>${temAcoes(p) ? `<button class="botao sec p" data-et="${p.id}">Etapa</button>` : ''}<button class="botao sec p" data-ab="${p.id}">${pode('pessoas.editar') ? 'Alterar' : 'Ver'}</button></div></li>`).join('')}</ul>`
        : `<div class="vazio">Nenhuma pessoa encontrada.${pode('pessoas.cadastrar') && !$('#busca').value ? '<br><button class="botao" id="novo2">Cadastrar o primeiro convertido</button>' : ''}</div>`;
      $('#novo2')?.addEventListener('click', () => editarPessoa(null, carregar));
    }
    $('#busca').oninput = () => { clearTimeout(tempo); tempo = setTimeout(carregar, 300); };
    $('#novo')?.addEventListener('click', () => editarPessoa(null, carregar));
    c.onclick = (ev) => {
      const b = ev.target.closest('button'); if (!b) return;
      if (b.dataset.st !== undefined) { filtroStatus = b.dataset.st; c.querySelectorAll('.chip').forEach((x) => x.classList.toggle('ativo', x === b)); carregar(); }
      if (b.dataset.ab) editarPessoa(b.dataset.ab, carregar);
      if (b.dataset.ficha) verFichaPessoa(c, b.dataset.ficha, () => VISTAS.pessoas(c));
      if (b.dataset.et) api('/pessoas/' + b.dataset.et).then((p) => acoesPessoa(p, carregar)).catch((e) => aviso(e.message, true));
    };
    await carregar();
  };

  const pode = (cod) => eu.permissoes === null || (eu.permissoes || []).includes(cod);

  async function editarPessoa(id, depois, contexto = {}) {
    const [p, cidades] = await Promise.all([
      id ? api('/pessoas/' + id) : Promise.resolve({ autoriza_dados: false }),
      api('/estrutura/cidades')
    ]);
    const cidadeAtual = p.cidade_id || contexto.cidade_id || eu.cidade_id;
    const comoChegou = await api('/config?tipo=COMO_CHEGOU&ativos=1' + (cidadeAtual ? '&cidade_id=' + cidadeAtual : ''));
    const minha = cidades.find((x) => String(x.id) === String(cidadeAtual));
    const congs = (minha?.congregacoes || []).map((g) => [g.id, g.nome]);
    const editavel = id ? pode('pessoas.editar') : pode('pessoas.cadastrar');
    const campos = [
      { nome: 'nome', rotulo: 'Nome completo', exemplo: 'João Carlos Pereira', obrigatorio: true, inteira: true },
      { nome: 'telefone', rotulo: 'Telefone / WhatsApp', tipo: 'tel' },
      { nome: 'cpf', rotulo: 'CPF' },
      { nome: 'nascimento', rotulo: 'Nascimento', tipo: 'date' },
      { nome: 'data_conversao', rotulo: 'Data da conversão', tipo: 'date', padrao: new Date().toISOString().slice(0, 10), obrigatorio: true },
      { nome: 'congregacao_id', rotulo: 'Congregação que vai participar', tipo: 'select', opcoes: congs, vazio: congs.length ? 'Selecione' : 'Nenhuma congregação cadastrada', obrigatorio: true },
      { nome: 'como_chegou_id', rotulo: 'Como chegou', tipo: 'select', opcoes: comoChegou.map((i) => [i.id, i.nome]), vazio: comoChegou.length ? 'Selecione' : 'Nenhuma opção configurada', obrigatorio: true,
        ajuda: comoChegou.length ? '' : 'Cadastre as opções em Configurações → Como chegou.' },
      { nome: 'endereco', rotulo: 'Endereço', obrigatorio: true },
      { nome: 'numero', rotulo: 'Número', obrigatorio: true, ajuda: 'Sem número? Escreva S/N.' },
      { nome: 'bairro', rotulo: 'Bairro', inteira: true },
      { nome: 'observacao', rotulo: 'Observação', tipo: 'textarea' },
      { nome: 'foto', rotulo: 'Foto', tipo: 'imagem' },
      { nome: 'autoriza_dados', rotulo: 'A pessoa autorizou o uso dos seus dados pela igreja', tipo: 'checkbox' }
    ];
    if (!id && eu.nivel === 1 && !contexto.campanha_id) {
      campos.unshift({ nome: 'cidade_id', rotulo: 'Cidade', tipo: 'select', opcoes: cidades.map(x => [x.id,x.nome + '/' + x.estado]), obrigatorio: true });
      p.cidade_id = cidadeAtual;
    }
    if (!editavel) {
      abrirModal(p.nome, `<p><span class="etiqueta ${p.status}">${STATUS[p.status]}</span></p><p>${h(p.telefone || '')}</p><p class="ajuda">Você pode ver, mas não alterar este cadastro.</p>`);
      return;
    }
    const salvo = await formulario(id ? 'Cadastro da pessoa' : 'Cadastrar convertido', campos, p, {
      salvar: id ? 'Salvar alterações' : 'Cadastrar',
      aoAbrir: f => {
        if (f.elements.cidade_id) f.elements.cidade_id.onchange = async () => {
          const cidade = cidades.find(x => String(x.id) === f.elements.cidade_id.value);
          preencher(f.elements.congregacao_id,(cidade?.congregacoes || []).map(g => [g.id,g.nome]),'Selecione');
          try { const itens=await api('/config?tipo=COMO_CHEGOU&ativos=1&cidade_id='+f.elements.cidade_id.value); preencher(f.elements.como_chegou_id,itens.map(x=>[x.id,x.nome]),'Selecione'); } catch(e) { aviso(e.message,true); }
        };
      },
      aoSalvar: (d) => api(id ? '/pessoas/' + id : '/pessoas', { metodo: id ? 'PUT' : 'POST',
        corpo: { ...d, ...(!id ? { campanha_id: contexto.campanha_id, cidade_id: d.cidade_id || cidadeAtual } : {}) } })
    });
    if (salvo) { aviso(id ? 'Cadastro atualizado.' : 'Convertido cadastrado.'); depois(); }
  }

  const temAcoes = (p) => pode('pessoas.editar') || pode('pessoas.excluir') || (!['BATIZADO', 'AFASTADO'].includes(p.status) && pode('batismo.registrar'));

  function acoesPessoa(p, depois) {
    const hoje = new Date().toISOString().slice(0, 10);
    const afastado = p.status === 'AFASTADO';
    const botoes = [];
    if (afastado && pode('pessoas.editar')) botoes.push(`<button class="botao" data-st="VOLTOU">Voltou à igreja (retorna para: ${STATUS[p.etapa_antes_afastar || 'CONVERTIDO'].toLowerCase()})</button>`);
    if (!afastado && p.status === 'CONVERTIDO' && pode('pessoas.editar')) botoes.push('<button class="botao" data-st="DISCIPULADO">Iniciar discipulado</button>');
    if (!afastado && p.status !== 'BATIZADO' && pode('batismo.registrar')) botoes.push('<button class="botao" data-st="BATIZADO" style="background:var(--noite)">Registrar batismo</button>');
    if (!afastado && pode('pessoas.editar')) botoes.push('<button class="botao" data-st="AFASTADO" style="background:var(--brasa)">Marcar como afastado</button>');
    if (!afastado && p.status !== 'CONVERTIDO' && pode('pessoas.editar')) botoes.push('<button class="botao sec" data-st="CONVERTIDO">Voltar para novo convertido</button>');
    if (pode('pessoas.excluir')) botoes.push('<button class="botao sec" data-excluir style="color:var(--perigo)">Excluir cadastro</button>');
    if (!botoes.length) return;
    abrirModal(`Etapa de ${p.nome}`,
      `<p>Etapa atual: <span class="etiqueta ${p.status}">${STATUS[p.status]}</span>
        ${afastado ? `<br><small class="ajuda">Afastou-se em ${dataBR(p.data_afastamento)}${p.motivo_afastamento ? ' — ' + h(p.motivo_afastamento) : ''}</small>` : ''}</p>
       ${!afastado && p.status !== 'BATIZADO' && pode('batismo.registrar') ? `<label class="campo">Data do batismo<input type="date" id="data-bat" value="${hoje}"></label>` : ''}
       ${!afastado && pode('pessoas.editar') ? `<details style="margin-top:12px"><summary class="ajuda">Dados do afastamento (se for marcar como afastado)</summary>
          <div class="form" style="margin-top:8px">
            <label class="campo">Data do afastamento<input type="date" id="data-afast" value="${hoje}"></label>
            <label class="campo">Motivo (opcional)<input id="motivo-afast" placeholder="Ex.: mudou de cidade; deixou de frequentar"></label>
          </div></details>` : ''}
       <div class="form" style="margin-top:12px">${botoes.join('')}</div>`);
    modal.querySelectorAll('[data-st]').forEach((b) => (b.onclick = async () => {
      if (b.dataset.st === 'AFASTADO' && !(await new Promise((ok) => ok(confirm(`Marcar ${p.nome} como afastado(a)?`))))) return;
      try {
        await api(`/pessoas/${p.id}/status`, { metodo: 'POST', corpo: {
          status: b.dataset.st, data_batismo: $('#data-bat', modal)?.value,
          data_afastamento: $('#data-afast', modal)?.value, motivo: $('#motivo-afast', modal)?.value } });
        modal.close(); aviso('Etapa atualizada.'); depois();
      } catch (e) { aviso(e.message, true); }
    }));
    $('[data-excluir]', modal)?.addEventListener('click', () => excluir('/pessoas/' + p.id, p.nome, depois));
  }

  // ================= Campanhas e acompanhamento =================
  const HOJE = () => new Date().toLocaleDateString('en-CA', { timeZone: 'America/Recife' });
  const SITUACOES_CAMPANHA = { PLANEJADA: 'Planejada', EM_ANDAMENTO: 'Em andamento', CONCLUIDA: 'Concluída', CANCELADA: 'Cancelada' };
  const RECORRENCIAS = { UNICA: 'Única', SEMANAL: 'Semanal', QUINZENAL: 'Quinzenal', MENSAL: 'Mensal' };
  const TIPOS_REGISTRO = { CONTATO: 'Contato', VISITA: 'Visita', AULA: 'Aula individual', OBSERVACAO: 'Observação', ENCAMINHAMENTO: 'Plano de acompanhamento', ETAPA: 'Etapa' };
  const opcoesObjeto = o => Object.entries(o);
  const resumoCampanha = r => `<div class="campanha-metricas">
    ${[['Alcançadas',r.alcancadas],['Contatadas',r.contatadas],['Discipulados',r.discipulados],['Batizados',r.batizados]].map(([t,n]) => `<div><b>${Number(n || 0)}</b><span>${t}</span></div>`).join('')}</div>`;
  VISTAS.campanhas = async c => {
    c.innerHTML = `<div class="cabecalho"><div><span class="operacao-kicker">EVANGELISMO</span><h1>${eu.nivel === 4 ? 'Minhas Campanhas' : 'Campanhas'}</h1><p>Planeje o trabalho e acompanhe as pessoas alcançadas.</p></div>
      ${pode('campanhas.gerenciar') ? '<button class="botao" id="nova-campanha">Nova campanha</button>' : ''}</div>
      <div class="filtros"><input type="search" id="busca-campanha" placeholder="Buscar campanha" aria-label="Buscar campanha">
      <select id="situacao-campanha" aria-label="Situação"><option value="">Todas as situações</option>${opcoesObjeto(SITUACOES_CAMPANHA).map(([k,t]) => `<option value="${k}">${t}</option>`).join('')}</select></div>
      <div class="grade duas" id="lista-campanhas"><p class="vazio">Carregando…</p></div>`;
    let pedido = 0, tempo;
    const carregar = async () => {
      const atual = ++pedido;
      const q = new URLSearchParams({ busca: $('#busca-campanha',c).value, status: $('#situacao-campanha',c).value });
      const r = await api('/campanhas?' + q);
      if (atual !== pedido || !$('#lista-campanhas',c)) return;
      $('#lista-campanhas',c).innerHTML = r.campanhas.length ? r.campanhas.map(x => `<article class="painel campanha-card">
        <div class="campanha-topo"><span class="etiqueta ${x.status === 'EM_ANDAMENTO' ? 'verde' : ''}">${SITUACOES_CAMPANHA[x.status]}</span><small>${h(x.cidade)}</small></div>
        <h2>${h(x.nome)}</h2><p class="ajuda">${h(x.tipo_nome || 'Campanha')} · ${dataBR(x.inicio)}${x.fim ? ' a ' + dataBR(x.fim) : ''}</p>
        <p>${h(x.local || 'Local a definir')}</p><p class="ajuda">${h(x.responsavel_nome || 'Sem responsável')} · ${x.total_equipe} na equipe</p>
        ${resumoCampanha(x)}<button class="botao sec" data-campanha="${x.id}">Abrir campanha</button></article>`).join('')
        : '<section class="painel vazio">Nenhuma campanha encontrada. Comece planejando o próximo trabalho.</section>';
    };
    const seguro = () => carregar().catch(e => aviso(e.message,true));
    $('#busca-campanha',c).oninput = () => { clearTimeout(tempo); tempo = setTimeout(seguro,300); };
    $('#situacao-campanha',c).onchange = seguro;
    $('#nova-campanha',c)?.addEventListener('click', () => editarCampanha(null, () => VISTAS.campanhas(c)).catch(e => aviso(e.message,true)));
    c.onclick = ev => { const b = ev.target.closest('[data-campanha]'); if (b) verCampanha(c,b.dataset.campanha).catch(e => aviso(e.message,true)); };
    await carregar();
  };
  async function editarCampanha(camp, depois) {
    const o = await api('/campanhas/opcoes' + (camp?.cidade_id ? '?cidade_id=' + camp.cidade_id : ''));
    const valores = camp ? { ...camp, equipe_ids: camp.equipe.map(x => x.id), congregacao_ids: camp.congregacoes.map(x => x.id) }
      : { inicio:HOJE(),status:'PLANEJADA',recorrencia:'UNICA',cidade_id:o.cidade_id,responsavel_id:eu.id,equipe_ids:[eu.id] };
    const campos = [
      {nome:'nome',rotulo:'Nome da campanha',obrigatorio:true,inteira:true,exemplo:'Evangelismo na praça'},
      ...(!camp && eu.nivel === 1 ? [{nome:'cidade_id',rotulo:'Cidade',tipo:'select',opcoes:o.cidades.map(x=>[x.id,x.nome+'/'+x.estado]),obrigatorio:true}] : []),
      {nome:'tipo_trabalho_id',rotulo:'Tipo de campanha',tipo:'select',opcoes:o.tipos.map(x=>[x.id,x.nome]),vazio:'Sem tipo definido'},
      {nome:'inicio',rotulo:'Data de início',tipo:'date',obrigatorio:true},
      {nome:'fim',rotulo:'Data final',tipo:'date'},
      {nome:'local',rotulo:'Local',obrigatorio:true,inteira:true},
      {nome:'recorrencia',rotulo:'Frequência',tipo:'select',opcoes:opcoesObjeto(RECORRENCIAS),vazio:false,
        ajuda:'Organiza a frequência do trabalho. Os encontros são registrados pela equipe.'},
      {nome:'status',rotulo:'Situação',tipo:'select',opcoes:opcoesObjeto(SITUACOES_CAMPANHA),vazio:false},
      {nome:'responsavel_id',rotulo:'Coordenador responsável',tipo:'select',opcoes:o.equipe.map(x=>[x.id,x.nome]),obrigatorio:true},
      {nome:'equipe_ids',rotulo:'Equipe participante',tipo:'multiselect',opcoes:o.equipe.map(x=>[x.id,x.nome])},
      {nome:'congregacao_ids',rotulo:'Congregações participantes',tipo:'multiselect',opcoes:o.congregacoes.map(x=>[x.id,x.nome])},
      {nome:'descricao',rotulo:'Planejamento e orientações',tipo:'textarea'}
    ];
    const salvo = await formulario(camp ? 'Alterar campanha' : 'Nova campanha',campos,valores,{
      aoAbrir: f => {
        if (!f.elements.cidade_id) return;
        let versao = 0;
        f.elements.cidade_id.onchange = async () => {
          const atual = ++versao, cidadeId = f.elements.cidade_id.value;
          const btn = modal.querySelector('button[type=submit]'); btn.disabled=true;
          try {
            const novas = await api('/campanhas/opcoes?cidade_id=' + cidadeId);
            if (atual !== versao) return;
            preencher(f.elements.responsavel_id,novas.equipe.map(x=>[x.id,x.nome]),'Selecione');
            preencher(f.elements.tipo_trabalho_id,novas.tipos.map(x=>[x.id,x.nome]),'Sem tipo definido');
            for (const [nome,itens] of [['equipe_ids',novas.equipe],['congregacao_ids',novas.congregacoes]]) {
              const antigo = f.querySelector(`fieldset:has(input[name="${nome}"])`) || [...f.querySelectorAll('fieldset')].find(x=>x.dataset.campo===nome);
              if (antigo) { const caixa = document.createElement('div'); caixa.innerHTML = campoHtml({...campos.find(x=>x.nome===nome),opcoes:itens.map(x=>[x.id,x.nome])},[]); antigo.replaceWith(caixa.firstElementChild); }
            }
          } catch (e) { aviso(e.message,true); } finally { if (atual===versao) btn.disabled=false; }
        };
        f.querySelectorAll('fieldset').forEach((el,i)=>el.dataset.campo=i===0?'equipe_ids':'congregacao_ids');
      },
      aoSalvar:d=>api(camp ? '/campanhas/'+camp.id : '/campanhas',{metodo:camp?'PUT':'POST',corpo:d})
    });
    if (salvo) { aviso('Campanha salva.'); await depois(); }
  }
  async function verCampanha(c,idCampanha) {
    const x = await api('/campanhas/'+idCampanha);
    c.innerHTML = `<div class="cabecalho"><div><button class="botao sec p" id="voltar-campanhas">← Campanhas</button><h1>${h(x.nome)}</h1>
      <p>${dataBR(x.inicio)} · ${h(x.local || 'Local a definir')} · ${RECORRENCIAS[x.recorrencia]}</p></div>
      ${x.pode_editar ? '<button class="botao sec" id="editar-campanha">Alterar campanha</button>' : ''}</div>
      <section class="painel campanha-card"><div class="campanha-topo"><span class="etiqueta">${SITUACOES_CAMPANHA[x.status]}</span></div>${resumoCampanha(x.resultados)}
      ${x.descricao ? `<p class="texto-historico">${h(x.descricao)}</p>` : ''}<p class="ajuda"><b>Equipe:</b> ${x.equipe.map(y=>h(y.nome)).join(', ') || 'A definir'}</p>
      <p class="ajuda"><b>Congregações:</b> ${x.congregacoes.map(y=>h(y.nome)).join(', ') || 'A definir'}</p>
      <p class="ajuda">Resultados das pessoas vinculadas, considerando sua evolução atual. A mesma pessoa pode participar de várias campanhas.</p></section>
      <section class="painel" style="margin-top:16px"><div class="cabecalho"><div><h2>Pessoas alcançadas</h2><p>Abra a ficha para definir o responsável e acompanhar.</p></div>
        ${x.pode_vincular ? '<div class="acoes"><button class="botao" id="cadastrar-campanha">Nova pessoa</button><button class="botao sec" id="vincular-pessoa">Vincular cadastro existente</button></div>' : ''}</div>
        ${x.pessoas.length ? `<ul class="lista">${x.pessoas.map(p=>`<li><div class="info"><strong>${h(p.nome)}</strong><small>${h(p.congregacao || 'Sem congregação')} · ${h(p.responsavel_nome || 'Sem responsável')}</small>
        <small>${p.proxima_acao ? h(p.proxima_acao)+' · '+dataBR(p.proxima_acao_data) : 'Sem próxima ação'}</small></div><span class="etiqueta ${p.status}">${STATUS[p.status]}</span><button class="botao sec p" data-ficha="${p.id}">Acompanhar</button></li>`).join('')}</ul>` : '<p class="vazio">Nenhuma pessoa vinculada ainda.</p>'}</section>`;
    $('#voltar-campanhas',c).onclick = () => VISTAS.campanhas(c);
    $('#editar-campanha',c)?.addEventListener('click',()=>editarCampanha(x,()=>verCampanha(c,x.id)).catch(e=>aviso(e.message,true)));
    $('#cadastrar-campanha',c)?.addEventListener('click',()=>editarPessoa(null,()=>verCampanha(c,x.id),{campanha_id:x.id,cidade_id:x.cidade_id}).catch(e=>aviso(e.message,true)));
    $('#vincular-pessoa',c)?.addEventListener('click',async()=>{
      try {
        const pessoas=await api('/pessoas?cidade_id='+x.cidade_id);
        const vinculados=new Set(x.pessoas.map(p=>String(p.id)));
        const disponiveis=pessoas.filter(p=>!vinculados.has(String(p.id)));
        if (!disponiveis.length) return aviso('Nenhum cadastro disponível para vincular. Cadastre uma nova pessoa.');
        if (await formulario('Vincular pessoa existente',[
          {nome:'busca_pessoa',rotulo:'Buscar na lista',ajuda:'Digite parte do nome para filtrar.'},
          {nome:'pessoa_id',rotulo:'Pessoa',tipo:'select',opcoes:disponiveis.map(p=>[p.id,p.nome+(p.telefone?' · '+p.telefone:'')]),obrigatorio:true}
        ],{},{
          aoAbrir:f=>{f.elements.busca_pessoa.oninput=()=>{
            const q=f.elements.busca_pessoa.value.toLocaleLowerCase('pt-BR');
            preencher(f.elements.pessoa_id,disponiveis.filter(p=>p.nome.toLocaleLowerCase('pt-BR').includes(q)).map(p=>[p.id,p.nome]),'Selecione');
          };},
          aoSalvar:d=>api('/campanhas/'+x.id+'/pessoas',{metodo:'POST',corpo:{pessoa_id:d.pessoa_id}})
        })) {aviso('Pessoa vinculada.'); await verCampanha(c,x.id);}
      } catch(e){aviso(e.message,true);}
    });
    c.querySelectorAll('[data-ficha]').forEach(b=>b.onclick=()=>verFichaPessoa(c,b.dataset.ficha,()=>verCampanha(c,x.id)).catch(e=>aviso(e.message,true)));
  }
  VISTAS.acompanhamento=async c=>{
    c.innerHTML=`<div class="cabecalho"><div><span class="operacao-kicker">CUIDADO COM PESSOAS</span><h1>Acompanhamento</h1><p>Cada pessoa com um responsável e uma próxima ação.</p></div>
      ${eu.nivel<=2 && pode('config.gerenciar')?'<button class="botao sec" id="prazo-contato">Prazo do primeiro contato</button>':''}</div>
      <div class="filtros"><input type="search" id="busca-acomp" placeholder="Buscar pessoa" aria-label="Buscar pessoa">
      <div class="chips">${[['PENDENTES','Precisam de atenção'],['SEM_RESPONSAVEL','Sem responsável'],['PRIMEIRO_CONTATO','Primeiro contato'],['ATRASADOS','Atrasados'],['TODOS','Todas as pessoas']].map(([k,t],i)=>`<button class="chip${i===0?' ativo':''}" data-filtro="${k}">${t}</button>`).join('')}</div></div>
      <section class="painel" id="lista-acomp"><p class="vazio">Carregando…</p></section>`;
    let filtro='PENDENTES',pedido=0,tempo;
    const carregar=async()=>{
      const atual=++pedido,q=new URLSearchParams({filtro,busca:$('#busca-acomp',c).value});
      const r=await api('/acompanhamento?'+q);
      if(atual!==pedido || !$('#lista-acomp',c))return;
      $('#lista-acomp',c).innerHTML=r.pessoas.length?`<ul class="lista">${r.pessoas.map(p=>`<li class="linha-acomp"><div class="info"><strong>${h(p.nome)}</strong><small>${h(p.cidade)} · ${h(p.congregacao || 'Sem congregação')}</small>
      <small>Responsável: ${h(p.responsavel_nome || 'A definir')}</small><small>${p.proxima_acao?h(p.proxima_acao)+' · '+dataBR(p.proxima_acao_data):'Sem próxima ação agendada'}</small>
      <div class="alertas-acomp">${p.sem_responsavel?'<span class="etiqueta laranja">Sem responsável</span>':''}${p.aguardando_contato?`<span class="etiqueta ${p.contato_atrasado?'laranja':''}">${p.contato_atrasado?'Primeiro contato atrasado':'Aguarda primeiro contato'}</span>`:''}${p.acao_atrasada?'<span class="etiqueta laranja">Ação atrasada</span>':''}</div></div>
      <button class="botao sec p" data-ficha="${p.id}">Abrir ficha</button></li>`).join('')}</ul>`:'<p class="vazio">Nenhuma pessoa neste filtro.</p>';
    };
    const seguro=()=>carregar().catch(e=>aviso(e.message,true));
    $('#busca-acomp',c).oninput=()=>{clearTimeout(tempo);tempo=setTimeout(seguro,300);};
    c.onclick=ev=>{
      const b=ev.target.closest('button');if(!b)return;
      if(b.dataset.filtro){filtro=b.dataset.filtro;c.querySelectorAll('[data-filtro]').forEach(x=>x.classList.toggle('ativo',x===b));seguro();}
      if(b.dataset.ficha)verFichaPessoa(c,b.dataset.ficha,()=>VISTAS.acompanhamento(c)).catch(e=>aviso(e.message,true));
    };
    $('#prazo-contato',c)?.addEventListener('click',async()=>{
      try{
        const o=await api('/campanhas/opcoes');
        const campos=[
          {nome:'cidade_id',rotulo:'Cidade',tipo:'select',opcoes:o.cidades.map(x=>[x.id,x.nome]),obrigatorio:true},
          {nome:'dias',rotulo:'Prazo em dias',tipo:'number',obrigatorio:true,ajuda:'De 1 a 90 dias após a data em que a pessoa foi alcançada.'}
        ];
        if(await formulario('Prazo do primeiro contato',campos,{cidade_id:o.cidade_id,dias:o.cidades.find(x=>String(x.id)===String(o.cidade_id))?.prazo_contato_dias || 2},{
          aoAbrir:f=>f.elements.cidade_id.onchange=()=>{f.elements.dias.value=o.cidades.find(x=>String(x.id)===f.elements.cidade_id.value)?.prazo_contato_dias || 2;},
          aoSalvar:d=>api('/acompanhamento/prazo',{metodo:'PUT',corpo:d})
        })){aviso('Prazo atualizado.');await carregar();}
      }catch(e){aviso(e.message,true);}
    });
    await carregar();
  };
  async function verFichaPessoa(c,pessoaId,voltar) {
    const r=await api('/acompanhamento/pessoas/'+pessoaId),p=r.pessoa;
    c.innerHTML=`<div class="cabecalho"><div><button class="botao sec p" id="voltar-ficha">← Voltar</button><h1>${h(p.nome)}</h1><p>${h(p.cidade)} · ${h(p.congregacao || 'Sem congregação')}</p></div>
      <span class="etiqueta ${p.status}">${STATUS[p.status]}</span></div>
      <div class="grade duas"><section class="painel"><h2>Plano de acompanhamento</h2><dl class="ficha-dados"><dt>Responsável</dt><dd>${h(p.responsavel_nome || 'A definir')}</dd>
      <dt>Próxima ação</dt><dd>${h(p.proxima_acao || 'A definir')}${p.proxima_acao_data?' · '+dataBR(p.proxima_acao_data):''}</dd><dt>Último contato registrado</dt><dd>${dataBR(p.ultimo_contato)||'Ainda não registrado'}</dd>
      <dt>Telefone</dt><dd>${h(p.telefone || 'Não informado')}</dd><dt>Endereço</dt><dd>${h([p.endereco,p.numero,p.bairro].filter(Boolean).join(', '))}</dd></dl>
      ${r.pode_registrar?'<button class="botao sec" id="plano-pessoa">Definir responsável e próxima ação</button>':''}</section>
      <section class="painel"><h2>Origem e evolução</h2><p>Alcançada em ${dataBR(p.data_conversao)}</p>
      ${p.data_batismo?`<p>Batizada em ${dataBR(p.data_batismo)}</p>`:''}
      <p class="ajuda">Campanhas em que participou:</p>${r.campanhas.length?`<ul class="lista">${r.campanhas.map(x=>`<li><div class="info"><strong>${h(x.nome)}</strong><small>Vinculada em ${dataBR(x.registrado_em)}</small></div></li>`).join('')}</ul>`:'<p class="ajuda">Sem campanha vinculada.</p>'}
      ${temAcoes(p)?'<button class="botao sec" id="etapa-ficha">Atualizar etapa</button>':''}</section></div>
      <section class="painel" style="margin-top:16px"><div class="cabecalho"><div><h2>Histórico de acompanhamento</h2><p>Contatos, visitas e atividades registradas pela equipe.</p></div>
      ${r.pode_registrar?'<button class="botao" id="registro-pessoa">Registrar atividade</button>':''}</div>
      ${r.historico.length?`<ol class="historico-pessoa">${r.historico.map(a=>`<li><span class="etiqueta">${TIPOS_REGISTRO[a.tipo]||h(a.tipo)}</span><small>${dataBR(a.data)} · ${h(a.usuario_nome || 'Equipe')}</small><p class="texto-historico">${h(a.observacao)}</p></li>`).join('')}</ol>`:'<p class="vazio">Nenhum acompanhamento registrado ainda.</p>'}</section>`;
    $('#voltar-ficha',c).onclick=voltar;
    const recarregar=()=>verFichaPessoa(c,p.id,voltar);
    $('#etapa-ficha',c)?.addEventListener('click',()=>acoesPessoa(p,recarregar));
    $('#plano-pessoa',c)?.addEventListener('click',async()=>{
      try{
        const o=r.pode_encaminhar?await api('/campanhas/opcoes?cidade_id='+p.cidade_id):null;
        const campos=[
          ...(o?[{nome:'responsavel_id',rotulo:'Responsável pelo acompanhamento',tipo:'select',opcoes:o.equipe.map(x=>[x.id,x.nome]),vazio:'Ainda sem responsável'}]:[]),
          {nome:'proxima_acao',rotulo:'Próxima ação',exemplo:'Visita de acolhimento'},
          {nome:'proxima_acao_data',rotulo:'Data da próxima ação',tipo:'date'}
        ];
        if(await formulario('Plano de acompanhamento',campos,p,{aoSalvar:d=>api('/acompanhamento/pessoas/'+p.id+'/plano',{metodo:'PUT',corpo:d})})){aviso('Plano atualizado.');await recarregar();}
      }catch(e){aviso(e.message,true);}
    });
    $('#registro-pessoa',c)?.addEventListener('click',async()=>{
      try{
        const campos=[
          {nome:'tipo',rotulo:'Atividade realizada',tipo:'select',opcoes:opcoesObjeto(TIPOS_REGISTRO).filter(([k])=>['CONTATO','VISITA','AULA','OBSERVACAO'].includes(k)),vazio:false},
          {nome:'data',rotulo:'Data da atividade',tipo:'date',obrigatorio:true},
          {nome:'observacao',rotulo:'Como foi o acompanhamento?',tipo:'textarea',obrigatorio:true},
          {nome:'concluir_acao',rotulo:'Concluir a ação que estava agendada',tipo:'checkbox'},
          {nome:'proxima_acao',rotulo:'Nova próxima ação'},
          {nome:'proxima_acao_data',rotulo:'Data da nova ação',tipo:'date'}
        ];
        if(await formulario('Registrar acompanhamento',campos,{tipo:'CONTATO',data:HOJE()},{aoSalvar:d=>api('/acompanhamento/pessoas/'+p.id+'/registros',{metodo:'POST',corpo:d})})){aviso('Atividade registrada.');await recarregar();}
      }catch(e){aviso(e.message,true);}
    });
  }

  // ================= Discipulado: currículos, módulos e lições =================
  // Perguntas de fixação em texto simples: um bloco por pergunta, primeira linha é a pergunta,
  // as linhas seguintes são as opções e a certa começa com *
  const EXEMPLO_PERGUNTAS = 'Quem nos salva?\n* Jesus Cristo\n- As boas obras\n- A religião\n\nO que é o batismo nas águas?\n* Testemunho público da fé\n- Condição para ir ao céu';
  function perguntasDeTexto(t) {
    return String(t || '').split(/\n\s*\n/).map((bloco) => {
      const linhas = bloco.split('\n').map((l) => l.trim()).filter(Boolean);
      if (linhas.length < 3) return null;
      let correta = 0;
      const opcoes = linhas.slice(1).map((l, i) => { if (l.startsWith('*')) correta = i; return l.replace(/^[*\-•]\s*/, ''); });
      return { pergunta: linhas[0], opcoes, correta };
    }).filter(Boolean);
  }
  const perguntasEmTexto = (lista) => (lista || []).map((p) =>
    [p.pergunta, ...p.opcoes.map((o, i) => (i === p.correta ? '* ' : '- ') + o)].join('\n')).join('\n\n');

  let curriculoAberto = null;
  window.addEventListener('hashchange', () => { curriculoAberto = null; });
  VISTAS.discipulado = async (c) => (curriculoAberto ? verCurriculo(c, curriculoAberto) : listaCurriculos(c));



  VISTAS['minhas-aulas'] = async c => {
    const r = await api('/nivel4/turmas');
    const fila = eu.nivel<=3 ? await api('/nivel4/encaminhados-batismo') : {alunos:[]};
    c.innerHTML = `<div class="cabecalho"><div><span class="operacao-kicker">DISCIPULADO</span><h1>Minhas Aulas</h1><p>Turmas e alunos vinculados ao seu usuário.</p></div></div>
      ${eu.nivel<=3 ? `<section class="painel"><h2>Encaminhados para batismo</h2>${fila.alunos.map(a=>`<div class="acoes" style="flex-wrap:wrap;justify-content:space-between;margin:8px 0"><span>${h(a.nome)} · ${h(a.turma)}</span>${eu.nivel<=2&&pode('batismo.registrar')?`<button class="botao p" data-batizar="${a.id}">Registrar batismo</button>`:''}</div>`).join('') || '<p>Nenhum encaminhamento pendente.</p>'}</section>` : ''}
      <div class="grade duas">${r.turmas.length ? r.turmas.map(t => `<section class="painel campanha-card"><h2>${h(t.nome)}</h2><p>${h(t.curriculo_nome)}</p>
      <p class="ajuda">${t.total_alunos} alunos · desde ${dataBR(t.data_inicio)}</p><button class="botao" data-turma="${t.id}">Abrir turma</button></section>`).join('')
      : '<section class="painel vazio">Você ainda não tem turmas atribuídas. A coordenação pode organizar as suas turmas.</section>'}</div>`;
    c.querySelectorAll('[data-batizar]').forEach(b=>b.onclick=async()=>{
      try{
        const aluno=fila.alunos.find(a=>String(a.id)===b.dataset.batizar);
        if(await formulario('Registrar batismo — '+aluno.nome,[{nome:'data_batismo',rotulo:'Data em que foi batizado',tipo:'date',obrigatorio:true},{nome:'confirmar',rotulo:'Confirmo que o batismo foi realizado',tipo:'checkbox'}],{}, {aoSalvar:d=>api('/nivel4/encaminhados-batismo/'+aluno.id+'/registrar',{metodo:'POST',corpo:d})})){aviso('Batismo registrado.');await VISTAS['minhas-aulas'](c);}
      }catch(e){aviso(e.message,true);}
    });
    c.querySelectorAll('[data-turma]').forEach(b => b.onclick = () => verTurmaProfessor(c,b.dataset.turma).catch(e => aviso(e.message,true)));
  };
  async function verTurmaProfessor(c,turmaId) {
    const [r,a] = await Promise.all([api('/nivel4/turmas/'+turmaId+'/alunos'),api('/nivel4/turmas/'+turmaId+'/aulas')]);
    c.innerHTML = `<div class="cabecalho"><div><button class="botao sec p" id="voltar-turmas">← Minhas Aulas</button><h1>${h(r.turma.nome)}</h1><p>Aulas e presenças registradas pela equipe.</p></div></div>
      <section class="painel"><h2>Alunos</h2><button class="botao p" id="inscrever-aluno">Inscrever aluno</button>${r.alunos.length ? `<ul class="lista">${r.alunos.map(p=>`<li><div class="info"><strong>${h(p.nome)}</strong><small>${p.presencas_confirmadas} presenças em ${p.total_aulas_ministradas} aulas · ${h(p.status)}</small></div><button class="botao sec p" data-progresso="${p.id}">Progresso</button>${['ATIVO','INSCRITO'].includes(p.status)&&!p.prova_concluida?`<button class="botao sec p" data-avaliar="${p.id}">Avaliação</button>`:''}${p.status==='CONCLUIDO'&&eu.nivel<=3&&pode('discipulado.turmas')?`<button class="botao sec p" data-diploma="${p.id}">Diploma</button>`:''}${p.encaminhado_batismo_em ? '<span class="etiqueta">Encaminhado</span>' : p.etapa_pessoa==='DISCIPULADO' && ['ATIVO','INSCRITO','CONCLUIDO'].includes(p.status) ? `<button class="botao sec p" data-encaminhar="${p.id}">Concluir e encaminhar</button>` : ''}</li>`).join('')}</ul>`:'<p class="vazio">Nenhum aluno inscrito ainda.</p>'}</section>
      <section class="painel" style="margin-top:16px"><h2>Aulas</h2><button class="botao p" id="programar-aula">Programar aula</button>${a.aulas.length ? `<ul class="lista">${a.aulas.map(x=>`<li><div class="info"><strong>${h(x.licao_titulo)}</strong><small>${dataBR(x.data_aula)} · ${h(x.local || x.tipo_aula)} · ${x.presentes} presentes</small></div><button class="botao sec p" data-chamada="${x.id}">Fazer chamada</button></li>`).join('')}</ul>`:'<p class="vazio">Nenhuma aula programada ainda.</p>'}</section>`;
    $('#voltar-turmas',c).onclick=()=>VISTAS['minhas-aulas'](c);
    $('#inscrever-aluno',c).onclick=async()=>{
      try{
        const filtro=await formulario('Buscar pessoa cadastrada',[{nome:'busca',rotulo:'Nome ou parte do nome'}],{}, {salvar:'Buscar'});
        if(!filtro)return;
        const resultado=await api('/nivel4/turmas/'+turmaId+'/candidatos?busca='+encodeURIComponent(filtro.busca||''));
        if(!resultado.pessoas.length)return aviso('Nenhuma pessoa disponível para inscrição.',true);
        if(await formulario('Inscrever aluno',[{nome:'pessoa_id',rotulo:'Pessoa',tipo:'select',obrigatorio:true,opcoes:resultado.pessoas.map(p=>[p.id,p.nome+' — '+(STATUS[p.status]||p.status)])}],{}, {aoSalvar:d=>api('/nivel4/turmas/'+turmaId+'/alunos',{metodo:'POST',corpo:d})})){aviso('Aluno inscrito no discipulado.');await verTurmaProfessor(c,turmaId);}
      }catch(e){aviso(e.message,true);}
    };
    $('#programar-aula',c).onclick=async()=>{
      try{
        const lista=await api('/discipulado/curriculos');
        const planos=await Promise.all(lista.curriculos.filter(k=>k.ativo&&!k.desativado_na_cidade).map(k=>api('/discipulado/curriculos/'+k.id)));
        const aulas=planos.flatMap(k=>k.modulos.flatMap(m=>m.licoes.map(l=>[l.id,l.titulo+' — '+k.nome])));
        if(!aulas.length)return aviso('Cadastre uma aula na biblioteca primeiro.',true);
        if(await formulario('Programar aula',[{nome:'licao_id',rotulo:'Aula',tipo:'select',opcoes:aulas,obrigatorio:true},{nome:'data_aula',rotulo:'Data',tipo:'date',obrigatorio:true},{nome:'hora_inicio',rotulo:'Hora',tipo:'time'},{nome:'local',rotulo:'Local'}],{}, {aoSalvar:d=>api('/nivel4/turmas/'+turmaId+'/aulas',{metodo:'POST',corpo:d})})){aviso('Aula programada.');await verTurmaProfessor(c,turmaId);}
      }catch(e){aviso(e.message,true);}
    };
    c.querySelectorAll('[data-avaliar]').forEach(b=>b.onclick=async()=>{
      try{
        const base='/nivel4/alunos/'+b.dataset.avaliar+'/avaliacao';
        const prova=await api(base+'/iniciar',{metodo:'POST'});
        const campos=prova.perguntas.map((p,i)=>({nome:'q'+i,rotulo:(i+1)+'. '+p.pergunta,tipo:'select',obrigatorio:true,opcoes:p.opcoes.map((o,j)=>[String(j),o])}));
        if(await formulario('Avaliação de discipulado',campos,{}, {salvar:'Corrigir avaliação',aoSalvar:async d=>{
          const respostas=prova.perguntas.map((p,i)=>{if(d['q'+i]===null||d['q'+i]===undefined||d['q'+i]==='')throw new Error('Responda todas as perguntas.');return Number(d['q'+i]);});
          const r=await api(base+'/responder',{metodo:'POST',corpo:{prova_id:prova.prova_id,respostas}});
          aviso(r.acertos+'/'+r.total+' acertos — '+r.percentual+'% — '+(r.aprovado?'Aprovado':'Abaixo da nota mínima'));
        }})){await verTurmaProfessor(c,turmaId);}
      }catch(e){aviso(e.message,true);}
    });
    c.querySelectorAll('[data-diploma]').forEach(b=>b.onclick=async()=>{
      try{
        const d=await api('/nivel4/alunos/'+b.dataset.diploma+'/diploma',{metodo:'POST'});
        abrirModal('Diploma de conclusão',`<section class="painel" style="text-align:center;padding:24px"><h2>IDE+</h2><h2>Diploma de conclusão do discipulado</h2><p>Certificamos que</p><h2>${h(d.nome)}</h2><p>concluiu o discipulado na turma ${h(d.turma)} em ${dataBR(d.data_conclusao)}.</p><p>Frequência: ${h(d.presenca??'—')}% · Nota: ${h(d.nota??'Não registrada')}</p><p>Código: ${h(d.numero)}</p></section>`,'<button class="botao sec" data-fechar>Fechar</button>');
      }catch(e){aviso(e.message,true);}
    });
    c.querySelectorAll('[data-progresso]').forEach(b=>b.onclick=async()=>{
      try{
        const p=await api('/nivel4/turmas/'+turmaId+'/alunos/'+b.dataset.progresso+'/progresso'), r=p.resumo;
        abrirModal(p.aluno.nome,`<p>${h(p.turma)} · ${h(STATUS[p.aluno.etapa]||p.aluno.etapa)}</p>
          <div class="grade duas"><section class="painel"><strong>${r.ministradas}/${r.previstas}</strong><p>Aulas ministradas</p></section><section class="painel"><strong>${r.frequencia===null?'—':r.frequencia+'%'}</strong><p>Frequência (mín. ${r.minimo}%)</p></section><section class="painel"><strong>${r.presentes}</strong><p>Presenças</p></section><section class="painel"><strong>${r.tarefas_concluidas}/${r.tarefas}</strong><p>Tarefas concluídas</p></section></div>
          ${p.aluno.encaminhado_batismo_em?'<p>Encaminhado para batismo: '+dataBR(p.aluno.encaminhado_batismo_em)+'</p>':''}
          ${p.aluno.data_batismo?'<p>Batizado em '+dataBR(p.aluno.data_batismo)+'</p>':''}
          <h3>Histórico de aulas</h3><ul class="lista">${p.aulas.map(a=>`<li><div class="info"><strong>${h(a.titulo)}</strong><small>${dataBR(a.data_aula)} · ${!a.ministrada?'Programada':a.presente?'Presente':a.presente===false?'Falta':'Sem registro'}${a.tarefa?' · Tarefa: '+(a.tarefa_concluida?'concluída':'pendente'):''}</small>${a.tarefa?'<p>'+h(a.tarefa)+'</p>':''}</div></li>`).join('')}</ul>`, '<button class="botao sec" data-fechar>Fechar</button>');
      }catch(e){aviso(e.message,true);}
    });
    c.querySelectorAll('[data-encaminhar]').forEach(b=>b.onclick=async()=>{
      try{
        if(!await confirmar('Concluir discipulado','Confirma que o aluno concluiu os ensinamentos e tarefas e está pronto para avaliação pastoral?',{botao:'Encaminhar',perigo:false}))return;
        await api('/nivel4/turmas/'+turmaId+'/alunos/'+b.dataset.encaminhar+'/encaminhar-batismo',{metodo:'POST',corpo:{confirmar:true}});
        aviso('Encaminhado para avaliação pastoral.');await verTurmaProfessor(c,turmaId);
      }catch(e){aviso(e.message,true);}
    });
    c.querySelectorAll('[data-chamada]').forEach(b=>b.onclick=async()=>{
      try {
        const aula=a.aulas.find(x=>String(x.id)===b.dataset.chamada);
        const chamada=await api('/nivel4/aulas/'+aula.id+'/presencas');
        const valores=Object.fromEntries(chamada.alunos.flatMap(p=>[['aluno_'+p.inscricao_id,p.presente],['tarefa_'+p.inscricao_id,p.tarefa_concluida]]));
        const campos=chamada.alunos.flatMap(p=>[{nome:'aluno_'+p.inscricao_id,rotulo:p.nome+' — Presença',tipo:'checkbox'},{nome:'tarefa_'+p.inscricao_id,rotulo:p.nome+' — Tarefa concluída',tipo:'checkbox'}]);
        if(!campos.length)return aviso('Esta turma ainda não tem alunos.');
        if(await formulario('Chamada — '+aula.licao_titulo,campos,valores,{aoSalvar:d=>api('/nivel4/aulas/'+aula.id+'/chamada',{
          metodo:'POST',corpo:{presencas:chamada.alunos.map(p=>({inscricao_id:p.inscricao_id,presente:d['aluno_'+p.inscricao_id],tarefa_concluida:d['tarefa_'+p.inscricao_id]}))}
        })})){aviso('Chamada salva.');await verTurmaProfessor(c,turmaId);}
      }catch(e){aviso(e.message,true);}
    });
  }
  async function listaCurriculos(c) {
    const { pode_criar, curriculos } = await api('/discipulado/curriculos');
    const gerencia = eu.nivel <= 2 || pode('discipulado.curriculo');
    const detalhe = (k) => [
      `${k.modulos} módulo(s)`, `${k.licoes} lição(ões)`,
      k.padrao ? (eu.nivel > 1 ? 'padrão da denominação' : '') : 'da sua cidade',
      !k.ativo || k.desativado_na_cidade ? 'desativado' : ''
    ].filter(Boolean).join(' · ');
    const botoes = (k) => {
      const b = [`<button class="botao sec p" data-abrir="${k.id}">Abrir</button>`];
      if (k.editavel) b.push(`<button class="botao sec p" data-ed="${k.id}">Alterar</button>`, `<button class="botao sec p" data-ex="${k.id}">Excluir</button>`);
      else if (k.padrao && eu.nivel > 1 && gerencia) {
        b.push(`<button class="botao sec p" data-copiar="${k.id}">Copiar para adaptar</button>`,
          `<button class="botao sec p" data-at="${k.id}">${k.desativado_na_cidade ? 'Reativar' : 'Desativar'}</button>`);
      }
      return `<div class="acoes" style="flex-wrap:wrap;justify-content:flex-end">${b.join('')}</div>`;
    };
    c.innerHTML = `
      <div class="cabecalho"><div><h1>Discipulado</h1>
        <p>Aulas e planos de aulas. Cadastre uma aula diretamente ou organize uma sequência opcional. ${eu.nivel === 1 ? 'O que você montar aqui é o padrão de toda a denominação.' : gerencia ? 'Use o padrão da denominação, desative o que não servir ou copie para adaptar à sua cidade.' : 'Consulte as lições que você vai ensinar.'}</p></div>
        ${pode_criar ? '<div class="acoes" style="flex-wrap:wrap"><button class="botao" id="nova-aula">Nova aula</button><button class="botao sec" id="importar-aulas">Importar 8 aulas iniciais</button><button class="botao sec" id="novo">Novo plano de aulas</button></div>' : ''}</div>
      <section class="painel">${curriculos.length ? `<ul class="lista">${curriculos.map((k) => `
        <li><div class="info"><strong>${h(k.nome)}</strong><small>${detalhe(k)}</small></div>${botoes(k)}</li>`).join('')}</ul>`
        : `<div class="vazio">${pode_criar ? 'Nenhuma aula ainda. Clique em Nova aula para começar.' : 'Nenhuma aula ou plano disponível ainda.'}</div>`}</section>`;

    const achar = (id) => curriculos.find((k) => String(k.id) === String(id));
    $('#importar-aulas') && ($('#importar-aulas').onclick=async()=>{
      try{
        if(!await confirmar('Biblioteca inicial','Importar oito aulas sugeridas para revisão e adaptação pela liderança? As aulas existentes serão preservadas.',{botao:'Importar',perigo:false}))return;
        const r=await api('/discipulado/biblioteca/importar-inicial',{metodo:'POST'});
        aviso(r.importadas+' aula(s) importada(s).');curriculoAberto=r.curriculo_id;rota();
      }catch(e){aviso(e.message,true);}
    });
    $('#nova-aula') && ($('#nova-aula').onclick = async () => {
      const r = await formulario('Nova aula de discipulado', [
        { nome:'titulo', rotulo:'Tema da aula', obrigatorio:true },
        { nome:'versiculos', rotulo:'Texto bíblico' },
        { nome:'objetivo', rotulo:'Objetivo', tipo:'textarea' },
        { nome:'resumo', rotulo:'Conteúdo da aula', tipo:'textarea' },
        { nome:'tarefa', rotulo:'Tarefa para o aluno', tipo:'textarea' },
        { nome:'slides_arquivo_id', rotulo:'Material (PDF ou imagem)', tipo:'arquivo', aceita:'application/pdf,image/*' },
        { nome:'video_url', rotulo:'Vídeo (link)' }
      ], {}, { aoSalvar:d=>api('/discipulado/aulas-biblioteca',{metodo:'POST',corpo:d}) });
      if(r){ aviso('Aula salva.'); rota(); }
    });
    $('#novo') && ($('#novo').onclick = () => editarCurriculo());
    c.onclick = async (ev) => {
      const b = ev.target.closest('button'); if (!b) return;
      if (b.dataset.abrir) { curriculoAberto = b.dataset.abrir; rota(); }
      if (b.dataset.ed) editarCurriculo(achar(b.dataset.ed));
      if (b.dataset.ex) excluir('/discipulado/curriculos/' + b.dataset.ex, achar(b.dataset.ex).nome, rota);
      if (b.dataset.at) {
        const k = achar(b.dataset.at);
        try { await api(`/discipulado/curriculos/${k.id}/cidade`, { metodo: 'POST', corpo: { ativo: !!k.desativado_na_cidade } }); aviso(k.desativado_na_cidade ? 'Currículo reativado.' : 'Currículo desativado na sua cidade.'); rota(); }
        catch (e) { aviso(e.message, true); }
      }
      if (b.dataset.copiar) {
        const k = achar(b.dataset.copiar);
        if (!(await confirmar('Copiar para adaptar', `Criar uma cópia de "${k.nome}" com todos os módulos e lições para a sua cidade? Você poderá alterar a cópia à vontade.`, { botao: 'Copiar', perigo: false }))) return;
        try { const n = await api(`/discipulado/curriculos/${k.id}/copiar`, { metodo: 'POST' }); aviso('Cópia criada.'); curriculoAberto = n.id; rota(); }
        catch (e) { aviso(e.message, true); }
      }
    };
  }

  async function editarCurriculo(k = { frequencia_minima: 75, nota_minima: 70, tentativas_prova: 2, ativo: true }, depois = rota) {
    const campos = [
      { nome: 'nome', rotulo: 'Nome do plano de aulas', exemplo: 'Discipulado Básico', obrigatorio: true, inteira: true },
      { nome: 'descricao', rotulo: 'Descrição', tipo: 'textarea', exemplo: 'Primeiros passos do novo convertido até o batismo' },
      { nome: 'frequencia_minima', rotulo: 'Frequência mínima (%)', tipo: 'number', exemplo: '75', ajuda: 'Presença mínima para ser aprovado.' },
      { nome: 'nota_minima', rotulo: 'Nota mínima na prova (%)', tipo: 'number', exemplo: '70' },
      { nome: 'tentativas_prova', rotulo: 'Tentativas na prova final', tipo: 'number', exemplo: '2' },
      ...(k.id ? [{ nome: 'ativo', rotulo: 'Plano ativo', tipo: 'checkbox' }] : [])
    ];
    const r = await formulario(k.id ? 'Alterar plano de aulas' : 'Novo plano de aulas', campos, k, {
      aoSalvar: (d) => api(k.id ? '/discipulado/curriculos/' + k.id : '/discipulado/curriculos', { metodo: k.id ? 'PUT' : 'POST', corpo: d })
    });
    if (r) { aviso('Plano salvo.'); depois(); }
  }

  async function verCurriculo(c, id) {
    let k;
    try { k = await api('/discipulado/curriculos/' + id); }
    catch { curriculoAberto = null; return listaCurriculos(c); }
    const total = k.modulos.reduce((n, m) => n + m.licoes.length, 0);
    const selos = (l) => [
      l.slides_arquivo_id || l.slides_url ? 'slides' : '', l.video_url ? 'vídeo' : '',
      l.perguntas?.length ? `${l.perguntas.length} pergunta(s)` : ''
    ].filter(Boolean).map((t) => `<span class="etiqueta">${t}</span>`).join(' ');
    let n = 0;
    c.innerHTML = `
      <div class="cabecalho"><div><button class="botao sec p" id="voltar">← Aulas e planos</button>
        <h1 style="margin-top:10px">${h(k.nome)}</h1>
        <p>${k.modulos.length} módulo(s) · ${total} lição(ões) · cerca de ${total} encontro(s) · presença mínima ${k.frequencia_minima}% · prova ${k.nota_minima}% (${k.tentativas_prova} tentativa(s))${k.editavel ? '' : ' · somente leitura'}</p></div>
        ${k.editavel ? '<div class="acoes" style="flex-wrap:wrap"><button class="botao sec" id="alterar">Alterar</button><button class="botao" id="novo-mod">Novo módulo</button></div>' : ''}</div>
      ${k.descricao ? `<section class="painel"><p style="margin:0">${h(k.descricao)}</p></section>` : ''}
      ${k.modulos.length ? k.modulos.map((m) => `
        <section class="painel">
          <div class="cabecalho" style="margin:0 0 6px"><div><h2 style="margin:0">Módulo ${m.ordem} — ${h(m.nome)}</h2>${m.descricao ? `<p>${h(m.descricao)}</p>` : ''}</div>
            ${k.editavel ? `<div class="acoes" style="flex-wrap:wrap"><button class="botao sec p" data-mod-ed="${m.id}">Alterar</button><button class="botao sec p" data-mod-ex="${m.id}">Excluir</button><button class="botao p" data-lic-nova="${m.id}">Nova aula</button></div>` : ''}</div>
          ${m.licoes.length ? `<ul class="lista">${m.licoes.map((l) => `
            <li><div class="info"><strong>${++n}. ${h(l.titulo)}</strong><small>${h(l.objetivo || l.versiculos || '')}</small><div style="margin-top:4px">${selos(l)}</div></div>
              <div class="acoes" style="flex-wrap:wrap;justify-content:flex-end"><button class="botao sec p" data-lic-ver="${l.id}">Ver</button>
              ${k.editavel ? `<button class="botao sec p" data-lic-ed="${l.id}">Alterar</button><button class="botao sec p" data-lic-ex="${l.id}">Excluir</button>` : ''}</div></li>`).join('')}</ul>`
            : '<div class="vazio">Nenhuma lição neste módulo.</div>'}
        </section>`).join('')
        : `<section class="painel"><div class="vazio">${k.editavel ? 'Crie o primeiro módulo, por exemplo “Fundamentos da Fé”.' : 'Este currículo ainda não tem módulos.'}</div></section>`}`;

    const modulo = (mid) => k.modulos.find((m) => String(m.id) === String(mid));
    const licao = (lid) => k.modulos.flatMap((m) => m.licoes).find((l) => String(l.id) === String(lid));
    $('#voltar').onclick = () => { curriculoAberto = null; rota(); };
    $('#alterar') && ($('#alterar').onclick = () => editarCurriculo(k));
    $('#novo-mod') && ($('#novo-mod').onclick = () => editarModulo());

    async function editarModulo(m = {}) {
      const r = await formulario(m.id ? 'Alterar módulo' : 'Novo módulo', [
        { nome: 'nome', rotulo: 'Nome do módulo', exemplo: 'Fundamentos da Fé', obrigatorio: true },
        { nome: 'ordem', rotulo: 'Ordem', tipo: 'number', exemplo: String(k.modulos.length + 1) },
        { nome: 'descricao', rotulo: 'Descrição', tipo: 'textarea', exemplo: 'Salvação, Bíblia e oração' }
      ], m, {
        aoSalvar: (d) => api(m.id ? '/discipulado/modulos/' + m.id : `/discipulado/curriculos/${k.id}/modulos`, { metodo: m.id ? 'PUT' : 'POST', corpo: d })
      });
      if (r) { aviso('Módulo salvo.'); rota(); }
    }

    async function editarLicao(mid, l = {}) {
      const valores = { ...l, perguntas_txt: perguntasEmTexto(l.perguntas), slides_arquivo_id: l.slides_arquivo_id || '' };
      const r = await formulario(l.id ? 'Alterar aula' : 'Nova aula', [
        { nome: 'titulo', rotulo: 'Tema da aula', exemplo: 'A salvação em Cristo', obrigatorio: true },
        { nome: 'ordem', rotulo: 'Ordem no módulo', tipo: 'number', exemplo: String((modulo(mid)?.licoes.length || 0) + 1) },
        { nome: 'objetivo', rotulo: 'Objetivo', tipo: 'textarea', exemplo: 'Que o aluno entenda que a salvação é pela graça' },
        { nome: 'versiculos', rotulo: 'Versículos-chave', exemplo: 'Efésios 2.8-9; João 3.16', inteira: true },
        { nome:'tarefa', rotulo:'Tarefa para o aluno', tipo:'textarea' },
        { nome: 'resumo', rotulo: 'Conteúdo da aula', tipo: 'textarea', exemplo: 'Comece perguntando o que a turma entende por salvação…' },
        { nome: 'slides_arquivo_id', rotulo: 'Slides (PDF)', tipo: 'arquivo', aceita: 'application/pdf,image/*', nomeAtual: l.slides_nome,
          ajuda: 'No PowerPoint ou Google Slides: Arquivo → Baixar → PDF. Até 15 MB.' },
        { nome: 'slides_url', rotulo: 'Ou link dos slides', exemplo: 'https://docs.google.com/presentation/…', inteira: true },
        { nome: 'video_url', rotulo: 'Vídeo (link do YouTube)', exemplo: 'https://youtu.be/…', inteira: true },
        { nome: 'perguntas_txt', rotulo: 'Perguntas de fixação', tipo: 'textarea', exemplo: EXEMPLO_PERGUNTAS,
          ajuda: 'Uma pergunta por bloco, separadas por uma linha em branco. Primeira linha: a pergunta. Depois as opções; a certa começa com *.' }
      ], valores, {
        aoSalvar: (d) => {
          const perguntas = perguntasDeTexto(d.perguntas_txt);
          if (d.perguntas_txt && !perguntas.length) throw new Error('As perguntas precisam de pelo menos 2 opções cada. Veja o exemplo no campo.');
          const corpo = { ...d, perguntas, slides_arquivo_id: d.slides_arquivo_id || null };
          delete corpo.perguntas_txt;
          return api(l.id ? '/discipulado/licoes/' + l.id : `/discipulado/modulos/${mid}/licoes`, { metodo: l.id ? 'PUT' : 'POST', corpo });
        }
      });
      if (r) { aviso('Aula salva.'); rota(); }
    }

    function verLicao(l) {
      const bloco = (t, v) => (v ? `<h3 style="margin:14px 0 4px">${t}</h3><p style="margin:0;white-space:pre-line">${h(v)}</p>` : '');
      abrirModal(l.titulo, `
        ${bloco('Objetivo', l.objetivo)}${bloco('Versículos-chave', l.versiculos)}${bloco('Conteúdo da aula', l.resumo)}${bloco('Tarefa para o aluno',l.tarefa)}
        <div class="acoes" style="flex-wrap:wrap;margin-top:16px">
          ${l.slides_arquivo_id ? `<button class="botao" data-abrir-arq="${l.slides_arquivo_id}">Abrir slides</button>` : ''}
          ${l.slides_url ? `<a class="botao sec" href="${h(l.slides_url)}" target="_blank" rel="noopener">Slides (link)</a>` : ''}
          ${l.video_url ? `<a class="botao sec" href="${h(l.video_url)}" target="_blank" rel="noopener">Ver vídeo</a>` : ''}
        </div>
        ${l.perguntas?.length ? `<h3 style="margin:18px 0 4px">Perguntas de fixação</h3><ol style="padding-left:20px;margin:0">${l.perguntas.map((p) => `
          <li style="margin-bottom:8px">${h(p.pergunta)}<ul style="margin:4px 0 0;padding-left:18px">${p.opcoes.map((o, i) => `<li>${i === p.correta ? '<strong>' + h(o) + ' ✓</strong>' : h(o)}</li>`).join('')}</ul></li>`).join('')}</ol>` : ''}`,
        '<button class="botao sec" data-fechar>Fechar</button>');
      modal.querySelector('[data-abrir-arq]')?.addEventListener('click', (e) => abrirArquivo(e.target.dataset.abrirArq));
    }

    c.onclick = (ev) => {
      const b = ev.target.closest('button'); if (!b) return;
      const d = b.dataset;
      if (d.modEd) editarModulo(modulo(d.modEd));
      if (d.modEx) excluir('/discipulado/modulos/' + d.modEx, modulo(d.modEx).nome + ' (e todas as suas lições)', rota);
      if (d.licNova) editarLicao(d.licNova);
      if (d.licEd) { const l = licao(d.licEd); editarLicao(l.modulo_id, l); }
      if (d.licEx) excluir('/discipulado/licoes/' + d.licEx, licao(d.licEx).titulo, rota);
      if (d.licVer) verLicao(licao(d.licVer));
    };
  }

  // ================= Configurações =================
  VISTAS.configuracoes = async (c) => {
    const tipos = await api('/config/tipos');
    const itens = await api('/config');
    const n1 = eu.nivel === 1;
    c.innerHTML = `
      <div class="cabecalho"><div><h1>Configurações</h1>
        <p>${n1 ? 'O que você define aqui é o padrão de todas as cidades. Cada Pastor Local pode desativar itens e acrescentar os seus.'
          : 'Você recebe o padrão da denominação. Desative o que não usa e acrescente as opções da sua cidade — elas valem para os níveis 3 e 4.'}</p></div></div>
      <div class="grade duas">${Object.entries(tipos).map(([t, nome]) => {
        const lista = itens.filter((i) => i.tipo === t);
        return `<section class="painel"><div class="cabecalho" style="margin-bottom:8px"><h2>${h(nome)}</h2><button class="botao sec p" data-novo="${t}">Adicionar</button></div>
          ${lista.length ? `<ul class="lista">${lista.map((i) => {
            const meu = n1 ? i.padrao : !i.padrao;
            const ativoAqui = n1 ? i.ativo : (i.padrao ? !i.desativado_na_cidade : i.ativo);
            return `<li><div class="info"><strong style="${ativoAqui ? '' : 'opacity:.55;text-decoration:line-through'}">${h(i.nome)}</strong>
              <small>${!n1 && i.padrao ? 'Padrão da denominação' : n1 ? 'Padrão' : 'Da sua cidade'}${ativoAqui ? '' : ' · desativado'}</small></div>
              <div class="acoes">
                <button class="botao sec p" data-alt="${i.id}">${ativoAqui ? 'Desativar' : 'Ativar'}</button>
                ${meu ? `<button class="botao sec p" data-ed="${i.id}">Alterar</button><button class="botao sec p" data-ex="${i.id}">Excluir</button>` : ''}
              </div></li>`;
          }).join('')}</ul>` : '<p class="ajuda">Nenhuma opção ainda.</p>'}</section>`;
      }).join('')}</div>`;

    const achar = (id) => itens.find((i) => String(i.id) === String(id));
    c.onclick = async (ev) => {
      const b = ev.target.closest('button'); if (!b) return;
      try {
        if (b.dataset.novo) {
          const r = await formulario('Nova opção — ' + tipos[b.dataset.novo], [{ nome: 'nome', rotulo: 'Nome', exemplo: EXEMPLO_TIPO[b.dataset.novo], obrigatorio: true, inteira: true }], {},
            { aoSalvar: (d) => api('/config', { metodo: 'POST', corpo: { tipo: b.dataset.novo, nome: d.nome } }) });
          if (r) { aviso('Opção adicionada.'); rota(); }
        }
        if (b.dataset.ed) {
          const i = achar(b.dataset.ed);
          const r = await formulario('Alterar opção', [{ nome: 'nome', rotulo: 'Nome', exemplo: EXEMPLO_TIPO[i.tipo], obrigatorio: true, inteira: true }], i,
            { aoSalvar: (d) => api('/config/' + i.id, { metodo: 'PUT', corpo: d }) });
          if (r) { aviso('Opção salva.'); rota(); }
        }
        if (b.dataset.alt) {
          const i = achar(b.dataset.alt);
          if (!n1 && i.padrao) await api(`/config/${i.id}/cidade`, { metodo: 'POST', corpo: { ativo: i.desativado_na_cidade } });
          else await api('/config/' + i.id, { metodo: 'PUT', corpo: { ativo: !i.ativo } });
          rota();
        }
        if (b.dataset.ex) excluir('/config/' + b.dataset.ex, achar(b.dataset.ex).nome, rota);
      } catch (e) { aviso(e.message, true); }
    };
  };

  // ================= Meu perfil =================
  VISTAS.perfil = async (c) => {
    c.innerHTML = `<div class="cabecalho"><div><h1>Meu perfil</h1><p>${h(NIVEIS[eu.nivel])}${eu.cargo ? ' · ' + h(eu.cargo) : ''}${eu.cidade ? ' · ' + h(eu.cidade) : ''}</p></div></div>
      <section class="painel" style="max-width:560px"><form class="form" id="f-perfil">
        ${campoHtml({ nome: 'foto', rotulo: 'Sua foto', tipo: 'imagem', ajuda: 'Aparece no topo do app.' }, eu.foto)}
        ${campoHtml({ nome: 'telefone', rotulo: 'Telefone', tipo: 'tel' }, eu.telefone)}
        <label class="campo">${eu.cpf ? 'CPF (login)' : 'E-mail (login)'}<input value="${h(eu.cpf || eu.email || '')}" disabled></label>
        <h3 style="margin-top:8px">Trocar senha</h3>
        ${campoHtml({ nome: 'senha_atual', rotulo: 'Senha atual', tipo: 'password', auto: 'current-password' })}
        ${campoHtml({ nome: 'senha_nova', rotulo: 'Nova senha', tipo: 'password', auto: 'new-password' })}
        <button class="botao" type="submit">Salvar perfil</button></form></section>`;
    const f = $('#f-perfil');
    f.querySelector('[data-imagem]').onchange = async (e) => {
      const url = await reduzirImagem(e.target.files[0]);
      f.elements.foto.value = url;
      const alvo = f.querySelector('.foto-campo img, .foto-campo .sem-foto');
      const img = document.createElement('img'); img.src = url; img.alt = ''; alvo.replaceWith(img);
    };
    f.onsubmit = async (e) => {
      e.preventDefault();
      try {
        await api('/auth/me', { metodo: 'PUT', corpo: { foto: f.elements.foto.value, telefone: f.elements.telefone.value, senha_atual: f.elements.senha_atual.value, senha_nova: f.elements.senha_nova.value } });
        aviso('Perfil salvo.'); await carregarEu(); rota();
      } catch (err) { aviso(err.message, true); }
    };
  };

  // ================= Nível 0 — Fornecedor =================
  async function inicioFornecedor(c) {
    const r = await api('/fornecedor/resumo');
    c.innerHTML = `<div class="cabecalho"><div><h1>Painel do fornecedor</h1><p>Clientes, planos e recebíveis do IDE+.</p></div>
      <a class="botao" href="#clientes">Novo cliente</a></div>
      <div class="numeros">
        <div><b>${r.clientes_ativos}</b><span>clientes ativos de ${r.clientes}</span></div>
        <div><b>${moeda(r.recebido_mes)}</b><span>recebido este mês</span></div>
        <div><b>${moeda(r.a_receber)}</b><span>a receber</span></div>
        <div><b style="color:${Number(r.vencido) ? 'var(--perigo)' : 'inherit'}">${moeda(r.vencido)}</b><span>vencido</span></div>
      </div>`;
  }

  VISTAS.clientes = async (c) => {
    const [lista, planos] = await Promise.all([api('/fornecedor/clientes'), api('/fornecedor/planos')]);
    c.innerHTML = `<div class="cabecalho"><div><h1>Clientes</h1><p>Cada novo cliente recebe o sistema vazio e o acesso do Pastor Presidente (Nível 1).</p></div>
      <button class="botao" id="novo">Novo cliente</button></div>
      <section class="painel">${lista.length ? `<ul class="lista">${lista.map((d) => `
        <li><div class="info"><strong>${h(d.nome)}</strong><small>${h(d.plano || 'Sem plano')} · ${d.congregacoes} congregações · ${d.usuarios} usuários · ${h(d.email_admin || '')}</small></div>
          <span class="etiqueta ${d.status === 'ATIVO' ? 'verde' : 'laranja'}">${d.status.toLowerCase()}</span>
          <div class="acoes"><button class="botao sec p" data-senha="${d.id}">Senha</button><button class="botao sec p" data-ed="${d.id}">Alterar</button><button class="botao sec p" data-ex="${d.id}">Excluir</button></div></li>`).join('')}</ul>`
        : '<div class="vazio">Nenhum cliente ainda.</div>'}</section>`;
    const opcPlanos = planos.filter((p) => p.ativo).map((p) => [p.id, `${p.nome} — ${moeda(p.preco_mensal)}${p.max_congregacoes ? ' · até ' + p.max_congregacoes + ' congregações' : ''}`]);
    const achar = (id) => lista.find((d) => String(d.id) === String(id));
    $('#novo').onclick = async () => {
      const r = await formulario('Novo cliente', [
        { nome: 'nome', rotulo: 'Denominação', exemplo: 'Igreja Batista Esperança', obrigatorio: true, inteira: true },
        { nome: 'plano_id', rotulo: 'Plano', tipo: 'select', opcoes: opcPlanos, vazio: false },
        { nome: 'contato_telefone', rotulo: 'Telefone de contato', tipo: 'tel' },
        { nome: 'admin_nome', rotulo: 'Nome do Pastor Presidente', obrigatorio: true },
        { nome: 'admin_email', rotulo: 'E-mail de acesso', tipo: 'email', obrigatorio: true, auto: 'off' },
        { nome: 'admin_senha', rotulo: 'Senha inicial', tipo: 'text', obrigatorio: true, auto: 'off', ajuda: 'Envie ao cliente; ele troca em Meu perfil.' }
      ], {}, { salvar: 'Criar cliente', aoSalvar: (d) => api('/fornecedor/clientes', { metodo: 'POST', corpo: d }) });
      if (r) { aviso('Cliente criado.'); rota(); }
    };
    c.onclick = async (ev) => {
      const b = ev.target.closest('button'); if (!b) return;
      if (b.dataset.senha) {
        const d = achar(b.dataset.senha);
        const r = await formulario('Nova senha do Pastor Presidente', [
          { nome: 'senha', rotulo: `Nova senha para ${d.email_admin || d.nome}`, tipo: 'text', obrigatorio: true, inteira: true, auto: 'off', ajuda: 'Envie ao cliente; ele troca em Meu perfil.' }
        ], {}, { salvar: 'Redefinir senha', aoSalvar: (v) => api(`/fornecedor/clientes/${d.id}/senha`, { metodo: 'POST', corpo: v }) });
        if (r) aviso('Senha redefinida.');
      }
      if (b.dataset.ed) {
        const d = achar(b.dataset.ed);
        const r = await formulario('Alterar cliente', [
          { nome: 'nome', rotulo: 'Denominação', exemplo: 'Igreja Batista Esperança', obrigatorio: true, inteira: true },
          { nome: 'plano_id', rotulo: 'Plano', tipo: 'select', opcoes: opcPlanos, vazio: false },
          { nome: 'status', rotulo: 'Situação', tipo: 'select', opcoes: [['ATIVO', 'Ativo'], ['SUSPENSO', 'Suspenso (sem acesso)'], ['CANCELADO', 'Cancelado']], vazio: false },
          { nome: 'contato_nome', rotulo: 'Contato' },
          { nome: 'contato_telefone', rotulo: 'Telefone', tipo: 'tel' }
        ], d, { aoSalvar: (v) => api('/fornecedor/clientes/' + d.id, { metodo: 'PUT', corpo: v }) });
        if (r) { aviso('Cliente salvo.'); rota(); }
      }
      if (b.dataset.ex) {
        const d = achar(b.dataset.ex);
        const r = await formulario('Excluir cliente', [{ nome: 'confirmar', rotulo: `Isso apaga todos os dados de "${d.nome}". Digite EXCLUIR para confirmar.`, obrigatorio: true, inteira: true }], {},
          { salvar: 'Excluir definitivamente', aoSalvar: (v) => api('/fornecedor/clientes/' + d.id, { metodo: 'DELETE', corpo: v }) });
        if (r) { aviso('Cliente excluído.'); rota(); }
      }
    };
  };

  VISTAS.planos = async (c) => {
    const lista = await api('/fornecedor/planos');
    c.innerHTML = `<div class="cabecalho"><div><h1>Planos</h1><p>Preço mensal e limite de congregações de cada plano.</p></div><button class="botao" id="novo">Novo plano</button></div>
      <section class="painel"><ul class="lista">${lista.map((p) => `
        <li><div class="info"><strong>${h(p.nome)}</strong><small>${moeda(p.preco_mensal)}/mês · ${p.max_congregacoes ? 'até ' + p.max_congregacoes + ' congregações' : 'congregações ilimitadas'} · ${p.clientes} cliente(s)${p.ativo ? '' : ' · inativo'}</small></div>
          <div class="acoes"><button class="botao sec p" data-ed="${p.id}">Alterar</button><button class="botao sec p" data-ex="${p.id}">Excluir</button></div></li>`).join('')}</ul></section>`;
    const campos = (id) => [
      { nome: 'nome', rotulo: 'Nome do plano', exemplo: 'Plano Igreja', obrigatorio: true },
      { nome: 'preco_mensal', rotulo: 'Preço mensal (R$)', tipo: 'number' },
      { nome: 'max_congregacoes', rotulo: 'Máximo de congregações', tipo: 'number', ajuda: 'Deixe em branco para ilimitado.' },
      ...(id ? [{ nome: 'ativo', rotulo: 'Plano ativo para novos clientes', tipo: 'checkbox' }] : [])
    ];
    const achar = (id) => lista.find((p) => String(p.id) === String(id));
    $('#novo').onclick = async () => { if (await formulario('Novo plano', campos(), {}, { aoSalvar: (d) => api('/fornecedor/planos', { metodo: 'POST', corpo: d }) })) { aviso('Plano criado.'); rota(); } };
    c.onclick = async (ev) => {
      const b = ev.target.closest('button'); if (!b) return;
      if (b.dataset.ed) { const p = achar(b.dataset.ed); if (await formulario('Alterar plano', campos(p.id), p, { aoSalvar: (d) => api('/fornecedor/planos/' + p.id, { metodo: 'PUT', corpo: d }) })) { aviso('Plano salvo.'); rota(); } }
      if (b.dataset.ex) excluir('/fornecedor/planos/' + b.dataset.ex, achar(b.dataset.ex).nome, rota);
    };
  };

  VISTAS.recebiveis = async (c) => {
    const [lista, clientes] = await Promise.all([api('/fornecedor/cobrancas'), api('/fornecedor/clientes')]);
    c.innerHTML = `<div class="cabecalho"><div><h1>Recebíveis</h1><p>Cobranças mensais dos clientes em planos pagos.</p></div>
      <div class="acoes"><button class="botao sec" id="gerar">Gerar cobranças do mês</button><button class="botao" id="nova">Nova cobrança</button></div></div>
      <section class="painel">${lista.length ? `<div class="rolagem"><table class="tabela"><thead><tr><th>Cliente</th><th>Mês</th><th>Vencimento</th><th class="n">Valor</th><th>Situação</th><th></th></tr></thead><tbody>
        ${lista.map((x) => `<tr><td>${h(x.cliente)}</td><td>${MESES[Number(x.competencia.slice(5, 7)) - 1]}/${x.competencia.slice(0, 4)}</td><td>${dataBR(x.vencimento)}</td><td class="n">${moeda(x.valor)}</td>
          <td><span class="etiqueta ${x.status === 'PAGA' ? 'verde' : x.atrasada ? 'laranja' : ''}">${x.status === 'PAGA' ? 'paga em ' + dataBR(x.pago_em) : x.atrasada ? 'atrasada' : x.status.toLowerCase()}</span></td>
          <td><div class="acoes">${x.status !== 'PAGA' ? `<button class="botao p" data-pagar="${x.id}">Receber</button>` : `<button class="botao sec p" data-abrir="${x.id}">Reabrir</button>`}<button class="botao sec p" data-ex="${x.id}">Excluir</button></div></td></tr>`).join('')}
      </tbody></table></div>` : '<div class="vazio">Nenhuma cobrança. Use “Gerar cobranças do mês” para criar as dos clientes em planos pagos.</div>'}</section>`;
    $('#gerar').onclick = async () => { const r = await api('/fornecedor/cobrancas/gerar', { metodo: 'POST', corpo: {} }); aviso(`${r.geradas} cobrança(s) gerada(s).`); rota(); };
    $('#nova').onclick = async () => {
      const hoje = new Date().toISOString().slice(0, 10);
      if (await formulario('Nova cobrança', [
        { nome: 'denominacao_id', rotulo: 'Cliente', tipo: 'select', opcoes: clientes.map((d) => [d.id, d.nome]), obrigatorio: true, inteira: true },
        { nome: 'competencia', rotulo: 'Mês de referência', tipo: 'date', padrao: hoje, obrigatorio: true },
        { nome: 'vencimento', rotulo: 'Vencimento', tipo: 'date', padrao: hoje, obrigatorio: true },
        { nome: 'valor', rotulo: 'Valor (R$)', tipo: 'number', obrigatorio: true },
        { nome: 'observacao', rotulo: 'Observação', tipo: 'textarea' }
      ], {}, { aoSalvar: (d) => api('/fornecedor/cobrancas', { metodo: 'POST', corpo: d }) })) { aviso('Cobrança criada.'); rota(); }
    };
    c.onclick = async (ev) => {
      const b = ev.target.closest('button'); if (!b) return;
      try {
        if (b.dataset.pagar) { await api('/fornecedor/cobrancas/' + b.dataset.pagar, { metodo: 'PUT', corpo: { status: 'PAGA' } }); aviso('Pagamento registrado.'); rota(); }
        if (b.dataset.abrir) { await api('/fornecedor/cobrancas/' + b.dataset.abrir, { metodo: 'PUT', corpo: { status: 'ABERTA' } }); rota(); }
        if (b.dataset.ex) excluir('/fornecedor/cobrancas/' + b.dataset.ex, 'esta cobrança', rota);
      } catch (e) { aviso(e.message, true); }
    };
  };

  // ================= Sessão =================
  async function carregarEu() {
    eu = await api('/auth/me');
    const logo = $('#topo-logo');
    logo.innerHTML = eu.logo ? `<img src="${h(eu.logo)}" alt="" style="width:40px;height:40px;border-radius:10px;object-fit:cover">` : (eu.nivel === 0 ? 'I+' : iniciais(eu.denominacao));
    $('#topo-den').textContent = eu.nivel === 0 ? 'IDE+ · Fornecedor' : eu.denominacao;
    $('#topo-sub').textContent = `${NIVEIS[eu.nivel]}${eu.cidade ? ' · ' + eu.cidade : ''}`;
    const av = $('#topo-avatar');
    av.innerHTML = eu.foto ? `<img src="${h(eu.foto)}" alt="" style="width:40px;height:40px;border-radius:50%;object-fit:cover">` : iniciais(eu.nome);
    $('#nivel-selo').textContent = `Nível ${eu.nivel} · ${NIVEIS[eu.nivel]}`;
    $('#menu').innerHTML = menuDoNivel(eu.nivel).map(([r, t, i]) => `<li><a href="#${r}" data-rota="${r}">${ico(i)}<span class="rotulo">${t}</span></a></li>`).join('');
  }

  // Sair sempre recarrega a página: quem entrar em seguida já pega a versão mais nova
  function sair() {
    localToken(null); eu = null;
    location.replace(location.pathname);
  }

  // Não deixe uma chamada de autenticação bloquear indefinidamente o acesso.
  async function comPrazo(promise, ms = 20000) {
    let timer;
    try {
      return await Promise.race([
        promise,
        new Promise((_, reject) => { timer = setTimeout(() => reject(new Error('O servidor demorou para responder. Tente novamente.')), ms); })
      ]);
    } finally { clearTimeout(timer); }
  }

  async function iniciar() {
    if (!localToken()) { $('#tela-login').hidden = false; $('#tela-app').hidden = true; return; }
    try {
      await comPrazo(carregarEu());
      $('#tela-login').hidden = true; $('#tela-app').hidden = false;
      if (eu.trocar_senha) return trocarSenhaObrigatoria();
      rota();
    } catch (err) {
      if (trocandoSenha) return;
      eu = null;
      $('#tela-app').hidden = true;
      $('#tela-login').hidden = false;
      const erro = $('#erro-login');
      erro.textContent = err?.message || 'Não foi possível carregar seu acesso. Tente novamente.';
      erro.hidden = false;
      // Só descarta a sessão se ela estiver realmente inválida.
      if (/sessão expirada|não autorizado|token inválido/i.test(erro.textContent)) localToken(null);
    }
  }

  let entrando = false;
  $('#form-login').onsubmit = async (e) => {
    e.preventDefault();
    if (entrando) return;
    entrando = true;
    const f = e.target, erro = $('#erro-login');
    const botao = f.querySelector('button[type="submit"]');
    erro.hidden = true;
    botao.disabled = true;
    botao.textContent = 'Entrando…';
    try {
      const r = await comPrazo(api('/auth/login', { metodo: 'POST', corpo: { login: f.elements.namedItem('login').value, senha: f.elements.namedItem('senha').value } }));
      if (!r?.token) throw new Error('O servidor não retornou uma sessão válida.');
      localToken(r.token);
      await iniciar();
      if ($('#tela-app').hidden) return;
      f.reset();
    } catch (err) { erro.textContent = err?.message || 'Falha ao entrar.'; erro.hidden = false; }
    finally { entrando = false; botao.disabled = false; botao.textContent = 'Entrar'; }
  };
  ligarCpf($('#form-login').elements.namedItem('login'), true);
  $('#sair').onclick = (e) => { e.preventDefault(); sair(); };
  $('#topo-avatar').onclick = () => (location.hash = '#perfil');
  $('#abrir-menu').onclick = () => {
    if (matchMedia('(min-width: 900px)').matches) { $('#tela-app').classList.toggle('recolhido'); return; }
    $('#lateral').classList.add('aberta'); $('#veu').hidden = false;
  };
  $('#veu').onclick = fecharMenu;
  window.addEventListener('hashchange', () => eu && rota());

  // Atualização automática também quando o app volta a aparecer na tela
  async function checarVersao() {
    try {
      const r = await fetch('/api/versao', { cache: 'no-store' });
      verificarVersao((await r.json()).versao);
    } catch { /* sem rede: tenta depois */ }
  }
  setInterval(checarVersao, 120000);
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') checarVersao(); });
  window.addEventListener('pageshow', checarVersao);
  window.addEventListener('focus', checarVersao);

  iniciar();
})();
