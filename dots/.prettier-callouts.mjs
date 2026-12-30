// Prettier plugin: keep the title line of a callout ("> [!note] Title") and
// images with a line of their own apart from the text around them, which
// `proseWrap: always` otherwise joins.
// https://github.com/prettier/prettier/issues/15479
import { realpathSync } from "node:fs";
import { createRequire } from "node:module";

// This file has no node_modules next to it, so use the prettier that is running
const require = createRequire(realpathSync(process.argv[1]));
const markdown = require("prettier/plugins/markdown");
const { hardline } = require("prettier/doc").builders;
const { mdast } = markdown.printers;

const EMBED = /!(\[\[[^\]\n]+\]\])/g;

// Prettier parses [[links]] but not ![[embeds]]: it prints text with those as it
// is, and indents it further on every run in a list. Make the [[...]] a link.
function splitEmbeds(node, options) {
  node.children = node.children?.flatMap((child) => {
    splitEmbeds(child, options);
    if (child.type !== "text") return [child];
    const { start, end } = child.position;
    // The value has no indentation or ">", so its offsets differ from the file's
    const source = options.originalText.slice(start.offset, end.offset);
    const embeds = [...child.value.matchAll(EMBED)];
    const sources = [...source.matchAll(EMBED)];
    if (embeds.length === 0 || embeds.length !== sources.length) return [child];

    const parts = [];
    let from = 0;
    let position = start;
    const add = (type, value, to) => {
      const before = source.slice(0, to).split("\n");
      const next = {
        line: start.line + before.length - 1,
        column: before.at(-1).length + (before.length > 1 ? 1 : start.column),
        offset: start.offset + to,
      };
      if (value)
        parts.push({ type, value, position: { start: position, end: next } });
      position = next;
    };
    embeds.forEach((embed, i) => {
      const link = sources[i].index + 1;
      add("text", child.value.slice(from, embed.index + 1), link);
      add("wikiLink", embed[1].slice(2, -2), link + embed[1].length);
      from = embed.index + embed[0].length;
    });
    add("text", child.value.slice(from), source.length);
    return parts;
  });
}

// Mark the spaces up to the first line break, returns whether that was found
function markTitle(node) {
  if (node.type === "break") return true;
  if (node.type === "whitespace") {
    node.keep = node.value === "\n" ? hardline : " ";
    return node.value === "\n";
  }
  return node.children?.some(markTitle) ?? false;
}

// Keep the line breaks around lines that only have images or ![[embeds]]
function markImages(paragraph) {
  const parts = paragraph.children.flatMap((node) =>
    node.type === "sentence" ? node.children : [node],
  );
  let start = null;
  let line = [];
  for (const part of [...parts, null]) {
    if (part && !(part.type === "whitespace" && part.value === "\n")) {
      if (part.type !== "whitespace" && part.value !== "") line.push(part);
      continue;
    }
    const onlyImages = line.every(
      ({ type, value }, i) =>
        type === "image" ||
        (type === "wikiLink" && line[i - 1]?.value === "!") ||
        (value === "!" && line[i + 1]?.type === "wikiLink"),
    );
    if (onlyImages && line.length > 0) {
      for (const lineBreak of [start, part]) {
        if (lineBreak) lineBreak.keep = hardline;
      }
    }
    start = part;
    line = [];
  }
}

function markLines(node) {
  if (node.type === "paragraph") markImages(node);
  const paragraph = node.children?.[0];
  const start = paragraph?.children?.[0]?.children?.[0]?.value;
  if (node.type === "blockquote" && /^\[![\w-]+\]/.test(start)) {
    markTitle(paragraph);
  }
  node.children?.forEach(markLines);
}

// Prettier takes the printer from the plugin that has the parser
export const { parsers } = markdown;

export const printers = {
  mdast: {
    ...mdast,
    async preprocess(ast, options) {
      splitEmbeds(ast, options);
      const result = await mdast.preprocess(ast, options);
      markLines(result);
      return result;
    },
    print: (path, options, print, args) =>
      path.node.keep ?? mdast.print(path, options, print, args),
  },
};
