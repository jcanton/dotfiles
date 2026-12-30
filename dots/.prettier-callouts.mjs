// Prettier plugin: keep the title line of a callout ("> [!note] Title") apart
// from its body, which `proseWrap: always` otherwise joins.
// https://github.com/prettier/prettier/issues/15479
import { realpathSync } from "node:fs";
import { createRequire } from "node:module";

// This file has no node_modules next to it, so use the prettier that is running
const require = createRequire(realpathSync(process.argv[1]));
const markdown = require("prettier/plugins/markdown");
const { hardline } = require("prettier/doc").builders;
const { mdast } = markdown.printers;

// Mark the spaces up to the first line break, returns whether that was found
function markTitle(node) {
  if (node.type === "break") return true;
  if (node.type === "whitespace") {
    node.inTitle = node.value === "\n" ? hardline : " ";
    return node.value === "\n";
  }
  return node.children?.some(markTitle) ?? false;
}

function markCallouts(node) {
  const paragraph = node.children?.[0];
  const start = paragraph?.children?.[0]?.children?.[0]?.value;
  if (node.type === "blockquote" && /^\[![\w-]+\]/.test(start)) {
    markTitle(paragraph);
  }
  node.children?.forEach(markCallouts);
}

// Prettier takes the printer from the plugin that has the parser
export const { parsers } = markdown;

export const printers = {
  mdast: {
    ...mdast,
    async preprocess(ast, options) {
      const result = await mdast.preprocess(ast, options);
      markCallouts(result);
      return result;
    },
    print: (path, options, print, args) =>
      path.node.inTitle ?? mdast.print(path, options, print, args),
  },
};
