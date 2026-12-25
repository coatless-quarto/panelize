// Turns a block of results into cells that readers can run, and back. The
// button is made here, so without JavaScript the block is a normal one.
(() => {
  const CELL = ".qwebr-interactive-area, .qpyodide-interactive-area";
  const RUN = ".qwebr-button-run, .qpyodide-button-run";
  const RUN_ALL = '[id^="qwebr-run-all"], [id^="qpyodide-run-all"]';
  const BUSY = ["queued", "installing", "running", "waiting"];

  const ICONS = {
    try: '<path d="M4.5 2.6v10.8L13.2 8z" fill="currentColor"/>',
    back: '<path d="M6.3 2.8 3 6.1l3.3 3.3M3.4 6.1h6.1a3.6 3.6 0 0 1 0 7.2H6.8" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/>'
  };

  const isBusy = (cell) => BUSY.includes(cell.dataset.phase);

  // Cells show the number of their last run until R or Python restarts.
  const hasRun = (cell) =>
    Boolean(cell.querySelector(".qwebr-run-number, .qpyodide-run-number")?.textContent);

  const isR = (cell) => cell.matches(".qwebr-interactive-area");

  const run = (cell) => {
    if (!isBusy(cell) && !hasRun(cell)) cell.querySelector(RUN)?.click();
  };

  class Block {
    constructor(root) {
      this.root = root;
      this.original = root.querySelector(":scope > .panelize-original");
      this.copy = root.querySelector(":scope > .panelize-copy");

      this.button = document.createElement("button");
      this.button.type = "button";
      this.button.className = "panelize-button";
      this.button.addEventListener("click", () => {
        if (this.isOpen) this.show(false);
        else this.try();
      });
      // Slides move on at the space bar, and would leave the button unpressed.
      this.button.addEventListener("keydown", (event) => {
        if (event.key === " " || event.key === "Enter") event.stopPropagation();
      });
      this.show(false);
      root.prepend(this.button);
    }

    get isOpen() {
      return !this.copy.hidden;
    }

    get cells() {
      return [...this.copy.querySelectorAll(CELL)];
    }

    show(copy) {
      this.copy.hidden = !copy;
      this.original.hidden = copy;
      const next = copy ? "back" : "try";
      this.button.dataset.next = next;
      this.button.innerHTML = `<svg viewBox="0 0 16 16" aria-hidden="true">${ICONS[next]}</svg>`;
      this.button.append(this.root.dataset[next]);
      globalThis.Reveal?.layout?.();
    }

    // Quarto ran the blocks from top to bottom, so this one may need what
    // those above it define. They run out of sight.
    try() {
      this.show(true);
      const { cells } = this;
      const above = blocks.slice(0, blocks.indexOf(this)).flatMap((block) => block.cells);
      above.filter((cell) => cells.some((own) => isR(own) === isR(cell))).forEach(run);
      cells.forEach(run);
    }
  }

  let blocks = [];

  document.addEventListener("DOMContentLoaded", () => {
    blocks = [...document.querySelectorAll(".panelize-swap")].map((root) => new Block(root));
  });

  document.addEventListener("click", ({ target }) => {
    // What runs should be in sight.
    if (target.closest?.(RUN_ALL)) {
      setTimeout(() => {
        for (const block of blocks) {
          if (!block.isOpen && block.cells.some(isBusy)) block.show(true);
        }
      });
    }

    // Browsers don't go to a figure or heading that is hidden, so go to its block.
    const link = target.closest?.('a[href*="#"]');
    if (!link || link.pathname !== location.pathname || link.hash.length < 2) return;
    const block = document
      .getElementById(decodeURIComponent(link.hash.slice(1)))
      ?.closest(".panelize-original[hidden]")?.parentElement;
    if (block) setTimeout(() => block.scrollIntoView());
  }, true);
})();
