#!/usr/bin/env node
const fs = require("fs");
const path = require("path");

const [,, input, output] = process.argv;
if (!input || !output) {
  console.error("usage: extract_asar.js <app.asar> <output-dir>");
  process.exit(2);
}

const data = fs.readFileSync(input);
const jsonSize = data.readUInt32LE(12);
const headerOffset = 16;
const header = JSON.parse(data.slice(headerOffset, headerOffset + jsonSize).toString("utf8"));
const contentOffset = headerOffset + jsonSize;

function writeTree(node, prefix = "") {
  for (const [name, entry] of Object.entries(node.files || {})) {
    const rel = path.join(prefix, name);
    if (entry.files) {
      writeTree(entry, rel);
      continue;
    }
    if (entry.unpacked) {
      continue;
    }
    const offset = contentOffset + Number(entry.offset || 0);
    const size = Number(entry.size || 0);
    const dest = path.join(output, rel);
    fs.mkdirSync(path.dirname(dest), { recursive: true });
    fs.writeFileSync(dest, data.slice(offset, offset + size));
  }
}

writeTree(header);
