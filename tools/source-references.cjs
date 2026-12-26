'use strict';

// Apply only to published prose. Keep source metadata, Git objects and API URLs intact.
// https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/autolinked-references-and-urls#avoiding-backlinks-to-linked-references
function quietReferences(value) {
  return value
    .replace(/\bhttps?:\/\/github\.com\/(?!UltraStar-CE\/)(?=[\w-]+\/[\w.-]+\/(?:issues|pull|discussions|commit|compare|tree|blob)\/)/gi,
      'https://redirect.github.com/')
    // Keep link labels readable without embedding a second, active reference.
    .replace(/(?<![\w./-])(?!UltraStar-CE\/)([\w-]+\/[\w.-]+)(#\d+\b|@[a-f0-9]{7,40}\b)/gi,
      (_, repo, ref) => repo + ' ' + ref.slice(1))
    .replace(/(?<![\w.+-])@(?=[a-z0-9])/gi, '');
}

module.exports = {quietReferences};
