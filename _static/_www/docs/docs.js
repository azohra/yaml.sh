(() => {
  const root = document.documentElement;
  root.classList.add('enhanced');

  document.querySelectorAll('[data-copy]').forEach((button) => {
    button.dataset.label = button.textContent || 'Copy';
    let resetTimer = 0;

    const scheduleReset = (delay) => {
      window.clearTimeout(resetTimer);
      resetTimer = window.setTimeout(() => {
        button.textContent = button.dataset.label;
        resetTimer = 0;
      }, delay);
    };

    button.addEventListener('click', async () => {
      const codeEl = button.closest('.code-block')?.querySelector('code');
      const text = codeEl?.textContent;
      if (!codeEl || !text) return;
      try {
        await navigator.clipboard.writeText(text.replace(/\n$/, ''));
        button.textContent = 'Copied';
        scheduleReset(1400);
      } catch {
        const selection = window.getSelection();
        if (selection) {
          const range = document.createRange();
          range.selectNodeContents(codeEl);
          selection.removeAllRanges();
          selection.addRange(range);
        }
        button.textContent = 'Selected';
        scheduleReset(1800);
      }
    });
  });

  const dialog = document.querySelector('[data-search-dialog]');
  const input = dialog?.querySelector('input');
  const results = dialog?.querySelector('.search-results');
  let indexPromise = null;
  let renderSeq = 0;

  const loadIndex = () => {
    if (!indexPromise) {
      indexPromise = fetch('/docs/search-index.json')
        .then((response) => {
          if (!response.ok) {
            throw new Error(`Search index request failed (${response.status})`);
          }
          return response.json();
        })
        .catch((error) => {
          indexPromise = null;
          throw error;
        });
    }
    return indexPromise;
  };

  const escapeRegex = (value) => value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

  const matchQuality = (haystack, term) => {
    if (!haystack || !haystack.includes(term)) return 0;
    const escaped = escapeRegex(term);
    if (new RegExp(`(?:^|[^a-z0-9_])${escaped}(?:$|[^a-z0-9_])`, 'i').test(haystack)) return 3;
    if (new RegExp(`(?:^|[^a-z0-9_])${escaped}`, 'i').test(haystack)) return 2;
    return 1;
  };

  const scoreEntry = (entry, terms, rawQuery) => {
    const title = (entry.title || '').toLowerCase();
    const section = (entry.section || '').toLowerCase();
    const text = (entry.text || '').toLowerCase();
    const sectionWeights = [0, 4, 22, 30];
    const titleWeights = [0, 3, 16, 24];
    const textWeights = [0, 1, 6, 10];

    let total = 0;
    for (const term of terms) {
      const sq = matchQuality(section, term);
      const tq = matchQuality(title, term);
      const bq = matchQuality(text, term);
      if (!sq && !tq && !bq) return -1;
      total += sectionWeights[sq] + titleWeights[tq] + textWeights[bq];
    }

    if (terms.length > 1) {
      if (section.includes(rawQuery)) total += 25;
      if (title.includes(rawQuery)) total += 20;
      if (text.includes(rawQuery)) total += 12;
    }
    if (section === rawQuery || title === rawQuery) total += 40;
    return total;
  };

  const makeExcerpt = (text, terms) => {
    if (!text) return '';
    const lower = text.toLowerCase();
    let bestPos = -1;
    for (const term of terms) {
      const re = new RegExp(`(?:^|[^a-z0-9_])${escapeRegex(term)}`, 'i');
      const match = re.exec(text);
      if (match) {
        const pos = match.index + (match[0].length - term.length);
        if (bestPos < 0 || pos < bestPos) bestPos = pos;
      }
    }
    if (bestPos < 0) {
      for (const term of terms) {
        const pos = lower.indexOf(term);
        if (pos >= 0 && (bestPos < 0 || pos < bestPos)) bestPos = pos;
      }
    }
    const maxLen = 110;
    if (text.length <= maxLen) return text;
    let start = bestPos > 32 ? bestPos - 32 : 0;
    if (start > 0) {
      const space = text.indexOf(' ', start);
      if (space > 0 && space - start < 14) start = space + 1;
    }
    let end = Math.min(text.length, start + maxLen);
    if (end < text.length) {
      const lastSpace = text.lastIndexOf(' ', end);
      if (lastSpace > start + 40) end = lastSpace;
    }
    const prefix = start > 0 ? '…' : '';
    const suffix = end < text.length ? '…' : '';
    return prefix + text.slice(start, end).trim() + suffix;
  };

  const buildHighlightedNodes = (snippet, terms) => {
    const fragment = document.createDocumentFragment();
    if (!snippet) return fragment;
    const unique = [...new Set(terms)].sort((a, b) => b.length - a.length);
    const re = new RegExp(`(${unique.map(escapeRegex).join('|')})`, 'gi');
    let lastIndex = 0;
    let match;
    while ((match = re.exec(snippet)) !== null) {
      if (match.index > lastIndex) {
        fragment.append(document.createTextNode(snippet.slice(lastIndex, match.index)));
      }
      const mark = document.createElement('mark');
      mark.textContent = match[0];
      fragment.append(mark);
      lastIndex = re.lastIndex;
      if (!match[0].length) re.lastIndex++;
    }
    if (lastIndex < snippet.length) {
      fragment.append(document.createTextNode(snippet.slice(lastIndex)));
    }
    return fragment;
  };

  const showMessage = (text) => {
    if (!results) return;
    results.replaceChildren();
    const message = document.createElement('p');
    message.className = 'search-hint';
    message.textContent = text;
    results.append(message);
  };

  const render = async () => {
    if (!input || !results) return;
    const seq = ++renderSeq;
    const rawQuery = input.value.toLowerCase().trim();
    const terms = rawQuery.split(/\s+/).filter(Boolean);
    if (!terms.length) {
      showMessage('Search commands, operators, YAML features, or tasks.');
      return;
    }

    const entries = await loadIndex();
    if (seq !== renderSeq) return;

    const scored = entries
      .map((entry) => ({ entry, score: scoreEntry(entry, terms, rawQuery) }))
      .filter((item) => item.score > 0)
      .sort((a, b) => b.score - a.score);

    const seenUrls = new Set();
    const perPage = new Map();
    const picked = [];
    for (const item of scored) {
      const { url } = item.entry;
      if (seenUrls.has(url)) continue;
      const pagePath = url.split('#')[0];
      const count = perPage.get(pagePath) || 0;
      if (count >= 3) continue;
      seenUrls.add(url);
      perPage.set(pagePath, count + 1);
      picked.push(item);
      if (picked.length >= 8) break;
    }

    results.replaceChildren();
    if (!picked.length) {
      showMessage('No matching page. Try fewer words.');
      return;
    }

    const fragment = document.createDocumentFragment();
    picked.forEach(({ entry }) => {
      const link = document.createElement('a');
      link.href = entry.url;

      const title = document.createElement('strong');
      title.textContent = entry.section ? `${entry.title} · ${entry.section}` : entry.title;
      link.append(title);

      const path = document.createElement('span');
      path.textContent = entry.url;
      link.append(path);

      const excerptText = makeExcerpt(entry.text, terms);
      if (excerptText) {
        const snippet = document.createElement('p');
        snippet.className = 'search-snippet';
        snippet.append(buildHighlightedNodes(excerptText, terms));
        link.append(snippet);
      }

      fragment.append(link);
    });
    results.append(fragment);
  };

  const renderSafely = async () => {
    try {
      await render();
    } catch {
      showMessage('Search is unavailable. The navigation still has every page.');
    }
  };

  const openSearch = async () => {
    if (!dialog || !input) return;
    if (!dialog.open) dialog.showModal();
    input.focus();
    await renderSafely();
  };

  document.querySelectorAll('[data-search-open]').forEach((button) => {
    button.addEventListener('click', openSearch);
  });

  input?.addEventListener('input', () => {
    renderSafely();
  });

  results?.addEventListener('click', (event) => {
    if (event.target instanceof Element && event.target.closest('a')) {
      dialog?.close();
    }
  });

  dialog?.addEventListener('keydown', (event) => {
    const links = results ? [...results.querySelectorAll('a')] : [];

    if (event.key === 'Enter' && document.activeElement === input) {
      event.preventDefault();
      if (links.length) {
        const targetHref = links[0].href;
        dialog.close();
        window.location.assign(targetHref);
      }
      return;
    }

    const current = links.indexOf(document.activeElement);

    if (current >= 0 && !event.metaKey && !event.ctrlKey && !event.altKey) {
      if (event.key.length === 1) {
        event.preventDefault();
        input.focus();
        input.value += event.key;
        renderSafely();
        return;
      }
      if (event.key === 'Backspace') {
        event.preventDefault();
        input.focus();
        input.value = input.value.slice(0, -1);
        renderSafely();
        return;
      }
    }

    if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
    if (!links.length) return;
    event.preventDefault();

    if (event.key === 'ArrowUp' && current === 0) {
      input.focus();
      return;
    }

    const step = event.key === 'ArrowDown' ? 1 : -1;
    const next = current < 0 ? (step > 0 ? 0 : links.length - 1) : (current + step + links.length) % links.length;
    links[next].focus();
  });

  dialog?.addEventListener('click', (event) => {
    if (event.target === dialog) dialog.close();
  });

  document.addEventListener('keydown', (event) => {
    const target = event.target instanceof Element ? event.target : document.activeElement;
    const typing =
      /INPUT|TEXTAREA|SELECT/.test(target?.tagName || '') ||
      Boolean(target && target.isContentEditable);
    const isSlash =
      event.key === '/' &&
      !typing &&
      !event.metaKey &&
      !event.ctrlKey &&
      !event.altKey;
    const isCmdK =
      (event.metaKey || event.ctrlKey) &&
      !event.altKey &&
      event.key.toLowerCase() === 'k';
    if (isSlash || isCmdK) {
      event.preventDefault();
      openSearch();
    }
  });

  document.querySelectorAll('.mobile-docs a').forEach((link) => {
    link.addEventListener('click', () => link.closest('details')?.removeAttribute('open'));
  });

  const tocLinks = [...document.querySelectorAll('.page-nav a[href^="#"]')];
  if (tocLinks.length && 'IntersectionObserver' in window) {
    const linkById = new Map(tocLinks.map((a) => [a.getAttribute('href').slice(1), a]));
    const headings = [...document.querySelectorAll('.doc-content h2[id], .doc-content h3[id]')]
      .filter((el) => linkById.has(el.id));
    let activeId = '';

    const setActive = (id) => {
      if (!id || id === activeId) return;
      activeId = id;
      tocLinks.forEach((a) => {
        const isCurrent = a === linkById.get(id);
        a.classList.toggle('active', isCurrent);
        if (isCurrent) a.setAttribute('aria-current', 'location');
        else a.removeAttribute('aria-current');
      });
    };

    if (headings.length) {
      const visible = new Set();
      const observer = new IntersectionObserver((entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) visible.add(entry.target.id);
          else visible.delete(entry.target.id);
        });
        const firstVisible = headings.find((h) => visible.has(h.id));
        if (firstVisible) {
          setActive(firstVisible.id);
        } else {
          const passed = headings.filter((h) => h.getBoundingClientRect().top <= 120);
          if (passed.length) setActive(passed[passed.length - 1].id);
        }
      }, { rootMargin: '-80px 0px -65% 0px', threshold: 0 });
      headings.forEach((h) => observer.observe(h));
    }
  }
})();
