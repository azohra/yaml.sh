(() => {
  const tabButtons = [...document.querySelectorAll('[data-demo]')];
  const demoPanels = document.querySelectorAll('.demo-panel');

  const selectTab = (button) => {
    tabButtons.forEach((item) => {
      const selected = item === button;
      item.setAttribute('aria-selected', String(selected));
      item.tabIndex = selected ? 0 : -1;
    });
    demoPanels.forEach((panel) => {
      panel.hidden = panel.id !== `panel-${button.dataset.demo}`;
    });
  };

  tabButtons.forEach((button, index) => {
    button.addEventListener('click', () => selectTab(button));
    button.addEventListener('keydown', (event) => {
      let nextIndex;
      if (event.key === 'ArrowRight') nextIndex = (index + 1) % tabButtons.length;
      else if (event.key === 'ArrowLeft') nextIndex = (index - 1 + tabButtons.length) % tabButtons.length;
      else if (event.key === 'Home') nextIndex = 0;
      else if (event.key === 'End') nextIndex = tabButtons.length - 1;
      else return;

      event.preventDefault();
      const next = tabButtons[nextIndex];
      selectTab(next);
      next.focus();
    });
  });

  const selectElementText = (element) => {
    const range = document.createRange();
    range.selectNodeContents(element);
    const selection = window.getSelection();
    if (!selection) return;
    selection.removeAllRanges();
    selection.addRange(range);
  };

  const resetTimers = new WeakMap();

  document.querySelectorAll('[data-copy]').forEach((button) => {
    const label = button.querySelector('span') || button;
    if (!button.dataset.label) button.dataset.label = label.textContent.trim();

    button.addEventListener('click', async () => {
      const source = document.getElementById(button.dataset.copy);
      if (!source) return;
      const text = (button.dataset.copyText || source.textContent || '').trim();

      const scheduleReset = () => {
        const previous = resetTimers.get(button);
        if (previous) window.clearTimeout(previous);
        resetTimers.set(button, window.setTimeout(() => {
          label.textContent = button.dataset.label;
          resetTimers.delete(button);
        }, 1600));
      };

      try {
        if (!navigator.clipboard || !navigator.clipboard.writeText) {
          throw new Error('Clipboard unavailable');
        }
        await navigator.clipboard.writeText(text);
        label.textContent = 'Copied';
        scheduleReset();
      } catch {
        selectElementText(source);
        label.textContent = 'Selected';
        scheduleReset();
      }
    });
  });
})();
