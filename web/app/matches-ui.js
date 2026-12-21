// Similarities describe the answer vectors; they are not predictions.
window.MutariMatches = (() => {
  function message(container, text) {
    container.replaceChildren();
    const paragraph = document.createElement('p');
    paragraph.className = 'text-slate-500';
    paragraph.textContent = text;
    container.appendChild(paragraph);
  }

  function render(container, matches) {
    container.replaceChildren();
    if (!matches.length) {
      message(container, 'No matches available yet. Complete your profile and check back later.');
      return;
    }
    for (const match of matches) {
      const card = document.createElement('div');
      card.className = 'flex items-start gap-4 rounded-xl border border-slate-300 dark:border-slate-700 bg-white dark:bg-slate-800 p-4 shadow';
      if (match.photo_url) {
        const photo = document.createElement('img');
        photo.src = match.photo_url;
        photo.alt = '';
        photo.className = 'h-12 w-12 rounded-full object-cover';
        card.appendChild(photo);
      }
      const details = document.createElement('div');
      const name = document.createElement('div');
      name.className = 'font-semibold';
      name.textContent = match.name || 'User';
      const score = document.createElement('div');
      score.className = 'text-sm text-slate-500 dark:text-slate-400';
      score.textContent = typeof match.score === 'number' && Number.isFinite(match.score)
        ? `Overall vector similarity: ${match.score} / 100`
        : 'Overall similarity unavailable';
      details.append(name, score);
      if (match.block_scores && typeof match.block_scores === 'object') {
        const note = document.createElement('p');
        note.className = 'mt-2 text-xs text-slate-500 dark:text-slate-400';
        note.textContent = 'Answer-vector similarity ranges from -100 (opposite) to 100 (same direction); it is not a prediction.';
        details.appendChild(note);
        const blocks = document.createElement('dl');
        blocks.className = 'mt-3 space-y-1 text-sm';
        for (const [block, value] of Object.entries(match.block_scores)) {
          const row = document.createElement('div');
          row.className = 'flex justify-between gap-4';
          const label = document.createElement('dt');
          label.textContent = block;
          const result = document.createElement('dd');
          result.textContent = typeof value === 'number' && Number.isFinite(value) ? `${value} / 100` : 'Unavailable';
          row.append(label, result);
          blocks.appendChild(row);
        }
        details.appendChild(blocks);
      }
      card.appendChild(details);
      container.appendChild(card);
    }
  }

  async function load(container) {
    message(container, 'Loading matches…');
    try {
      const response = await Mutari.mcp('/matches');
      const data = await response.json();
      if (response.status === 401) return 'unauthorized';
      if (!response.ok) throw new Error(data.error || 'Unable to load matches.');
      if (!Array.isArray(data.matches)) throw new Error('Unexpected response from the server.');
      render(container, data.matches);
      return 'ok';
    } catch (error) {
      message(container, error.message || 'Unable to load matches. Please try again.');
      return 'error';
    }
  }

  return { load, render };
})();
