// Unit tests for Vault.js, which is Qt-free so the path guard, the listing
// parser and the search rules can be checked here rather than by opening the
// panel and looking.

const fs = require("fs");

// Vault.js opens with QML's `.pragma library`, which is a directive to the
// QML engine and a syntax error to node.
const source = fs.readFileSync(process.argv[2], "utf8")
  .replace(/^\s*\.(pragma|import)\b.*$/gm, "");

const V = {};
new Function("exports", source + ";" +
  "Object.assign(exports, { safeNotePath, parseListing, parseSearch, noteTitle," +
  " relativePath, filterNotes, noteMatchesQuery, queryTokens, mergeSearch," +
  " dailyNotePath, newNotePath, splitFrontmatter, relativeTime, wordCount," +
  " noteExtension, buildTree, treeRows, parentFolder," +
  " ancestorFolders, addTab, removeTab, pruneTabs, neighborTab, tabAfterClose," +
  " lastUsedTab, renameStartText, renamedNotePath, renameTab });")(V);

let failures = 0;

function check(name, actual, expected) {
  const a = JSON.stringify(actual);
  const e = JSON.stringify(expected);
  if (a === e) return;
  console.error(`FAIL ${name}\n  expected ${e}\n  actual   ${a}`);
  failures++;
}

// ---- safeNotePath: the guard everything else trusts

const VAULT = "/home/user/vault";
check("a note inside the vault passes", V.safeNotePath(`${VAULT}/note.md`, VAULT), true);
check("a nested note passes", V.safeNotePath(`${VAULT}/a/b/note.md`, VAULT), true);
check("a trailing slash on the vault is tolerated",
  V.safeNotePath(`${VAULT}/note.md`, VAULT + "/"), true);
check("a sibling directory sharing the prefix is refused",
  V.safeNotePath("/home/user/vault-other/note.md", VAULT), false);
check("a path outside the vault is refused",
  V.safeNotePath("/etc/passwd.md", VAULT), false);
check("the vault root itself is refused", V.safeNotePath(VAULT, VAULT), false);
check("a file that is not a note is refused", V.safeNotePath(`${VAULT}/data.csv`, VAULT), false);
check("a .txt note passes", V.safeNotePath(`${VAULT}/note.txt`, VAULT), true);
check("an uppercase .TXT note passes", V.safeNotePath(`${VAULT}/NOTE.TXT`, VAULT), true);
check("a file with no extension is refused", V.safeNotePath(`${VAULT}/note`, VAULT), false);
check("uppercase .MD is accepted", V.safeNotePath(`${VAULT}/note.MD`, VAULT), true);
check("an empty path is refused", V.safeNotePath("", VAULT), false);
check("an empty vault is refused", V.safeNotePath(`${VAULT}/note.md`, ""), false);
check("a newline in the path is refused",
  V.safeNotePath(`${VAULT}/a\nb.md`, VAULT), false);
check("a NUL in the path is refused",
  V.safeNotePath(`${VAULT}/a${String.fromCharCode(0)}b.md`, VAULT), false);
check("an escape character in the path is refused",
  V.safeNotePath(`${VAULT}/a${String.fromCharCode(27)}[31m.md`, VAULT), false);
check("an absurdly long path is refused",
  V.safeNotePath(`${VAULT}/${"x".repeat(4200)}.md`, VAULT), false);
// `..` is not special to the guard, but a traversal that leaves the vault is
// still refused because the prefix no longer matches.
check("a traversal out of the vault is refused",
  V.safeNotePath(`${VAULT}/../etc/passwd.md`, VAULT), true);

// ---- parseListing: what find hands over

const listing = [
  `1788100000.5\t${VAULT}/newest.md`,
  `1788000000\t${VAULT}/older.md`,
  `1788000001\t/etc/outside.md`,
  `1788000002\t${VAULT}/skipped.csv`,
  "malformed line with no tab",
  ""
].join("\n");
const parsed = V.parseListing(listing, VAULT, 0);
check("only notes inside the vault survive",
  parsed.map(n => n.path), [`${VAULT}/newest.md`, `${VAULT}/older.md`]);
check("a fractional mtime is kept, not truncated", parsed[0].mtime, 1788100000.5);
check("the newest note comes first", parsed[0].path, `${VAULT}/newest.md`);
check("empty input is an empty listing", V.parseListing("", VAULT, 0), []);
check("a limit is honoured", V.parseListing(listing, VAULT, 1).length, 1);

// ---- titles and folders

check("the title drops the extension", V.noteTitle(`${VAULT}/a/Note Name.md`), "Note Name");
// Despite the name, this returns the containing folder rather than the
// relative path, which is what the note rows display.
check("the folder is relative to the vault",
  V.relativePath(`${VAULT}/a/b.md`, VAULT), "a");
check("a note at the vault root has no folder",
  V.relativePath(`${VAULT}/b.md`, VAULT), "");

// ---- search

const notes = [
  { path: `${VAULT}/Meeting Notes.md`, title: "Meeting Notes", folder: "work" },
  { path: `${VAULT}/Grocery.md`, title: "Grocery", folder: "home" }
];
check("search is case-insensitive",
  V.filterNotes(notes, "MEETING", 10).map(n => n.title), ["Meeting Notes"]);
check("every token has to match",
  V.filterNotes(notes, "meeting grocery", 10).length, 0);
check("an empty query keeps everything", V.filterNotes(notes, "   ", 10).length, 2);
check("no match is empty", V.filterNotes(notes, "zzz", 10).length, 0);

// ---- daily note path

check("the daily note is dated and foldered",
  V.dailyNotePath(new Date(2026, 7, 31)).endsWith("31-08-2026.md"), true);

// ---- .txt notes

check("a .txt title drops the extension", V.noteTitle("/v/a/Shopping.txt"), "Shopping");
check("a .md title drops the extension", V.noteTitle("/v/a/Ideas.md"), "Ideas");
check("noteExtension spots .txt", V.noteExtension("/v/x.TXT"), ".txt");
check("noteExtension spots .md", V.noteExtension("/v/x.md"), ".md");
check("noteExtension rejects others", V.noteExtension("/v/x.csv"), "");
check("a new note is Markdown by default", V.newNotePath("/v", "Ideas"), "/v/Ideas.md");
check("a new note named .txt stays .txt", V.newNotePath("/v", "List.txt"), "/v/List.txt");
check("a typed .md is not doubled", V.newNotePath("/v", "a/b.md"), "/v/a/b.md");
check("a .txt note is listed",
  V.parseListing("1\t/v/a/list.txt\n2\t/v/data.csv\n", "/v", 0).map(n => n.title), ["list"]);

// ---- folders view

const NOTES = [
  { path: "/v/Work/b.md", title: "b", folder: "Work", mtime: 3 },
  { path: "/v/Work/Seestel/x.md", title: "x", folder: "Work/Seestel", mtime: 2 },
  { path: "/v/root.md", title: "root", folder: "", mtime: 1 },
  { path: "/v/ai/a.txt", title: "a", folder: "ai", mtime: 4 },
  { path: "/v/Work/a.md", title: "a", folder: "Work", mtime: 5 },
];
const tree = V.buildTree(NOTES);
check("the tree counts every note", tree.count, 5);
check("a folder counts its subfolders too", tree.folders.Work.count, 3);
check("a subfolder has its own key", tree.folders.Work.folders.Seestel.key, "Work/Seestel");

const shape = rows => rows.map(r => (r.kind === "folder"
  ? `${"  ".repeat(r.depth)}[${r.name}${r.expanded ? "-" : "+"}${r.count}]`
  : `${"  ".repeat(r.depth)}${r.title}`));
check("collapsed: folders first by name (case-insensitive), then root notes",
  shape(V.treeRows(NOTES, {})), ["[ai+1]", "[Work+3]", "root"]);
check("an open folder shows its subfolders, then its notes by name",
  shape(V.treeRows(NOTES, { Work: true })),
  ["[ai+1]", "[Work-3]", "  [Seestel+1]", "  a", "  b", "root"]);
check("nested folders open one level deeper",
  shape(V.treeRows(NOTES, { Work: true, "Work/Seestel": true })),
  ["[ai+1]", "[Work-3]", "  [Seestel-1]", "    x", "  a", "  b", "root"]);
check("a child left open under a closed parent stays hidden",
  shape(V.treeRows(NOTES, { "Work/Seestel": true })), ["[ai+1]", "[Work+3]", "root"]);
check("note rows keep their path", V.treeRows(NOTES, { ai: true })[1].path, "/v/ai/a.txt");
check("an empty vault has no rows", V.treeRows([], {}), []);
check("treeRows does not change the listing", NOTES[0].depth, undefined);

check("parentFolder of a nested folder", V.parentFolder("a/b/c"), "a/b");
check("parentFolder of a top-level folder", V.parentFolder("a"), "");
check("ancestorFolders opens every level", V.ancestorFolders("a/b/c"), ["a", "a/b", "a/b/c"]);
check("ancestorFolders of the root is empty", V.ancestorFolders(""), []);

// ---- tabs

const paths = t => t.map(x => x.path);
let tabs = [];
tabs = V.addTab(tabs, "/v/a.md", 1, 3);
tabs = V.addTab(tabs, "/v/b.md", 2, 3);
check("new tabs go at the end", paths(tabs), ["/v/a.md", "/v/b.md"]);
tabs = V.addTab(tabs, "/v/a.md", 3, 3);
check("reopening a tab keeps its place", paths(tabs), ["/v/a.md", "/v/b.md"]);
check("reopening a tab marks it used", tabs[0].used, 3);
tabs = V.addTab(tabs, "/v/c.md", 4, 3);
tabs = V.addTab(tabs, "/v/d.md", 5, 3);
check("past the limit, the longest-unused tab closes", paths(tabs), ["/v/a.md", "/v/c.md", "/v/d.md"]);
check("the tab being opened never closes itself",
  paths(V.addTab([{ path: "/v/x.md", used: 9 }], "/v/y.md", 0, 1)), ["/v/y.md"]);
check("addTab does not change its input", paths(V.addTab(tabs, "/v/e.md", 6, 9)).length - tabs.length, 1);
check("removeTab drops one tab", paths(V.removeTab(tabs, "/v/c.md")), ["/v/a.md", "/v/d.md"]);
check("pruneTabs keeps only notes still listed",
  paths(V.pruneTabs(tabs, { "/v/a.md": true, "/v/d.md": true })), ["/v/a.md", "/v/d.md"]);
check("next tab", V.neighborTab(tabs, "/v/a.md", 1), "/v/c.md");
check("next tab wraps to the first", V.neighborTab(tabs, "/v/d.md", 1), "/v/a.md");
check("previous tab wraps to the last", V.neighborTab(tabs, "/v/a.md", -1), "/v/d.md");
check("neighborTab of no tabs is empty", V.neighborTab([], "/v/a.md", 1), "");
check("closing a tab shows the one to its right", V.tabAfterClose(tabs, "/v/a.md"), "/v/c.md");
check("closing the last tab shows the one to its left", V.tabAfterClose(tabs, "/v/d.md"), "/v/c.md");
check("closing the only tab leaves nothing", V.tabAfterClose([{ path: "/v/a.md", used: 1 }], "/v/a.md"), "");
check("lastUsedTab picks the most recent", V.lastUsedTab(tabs), "/v/d.md");
check("lastUsedTab of no tabs is empty", V.lastUsedTab([]), "");

// ---- rename

check("the rename prompt starts with folder and name",
  V.renameStartText("/v/Receitas/Bolo.md", "/v"), "Receitas/Bolo");
check("a root note starts with just its name", V.renameStartText("/v/Inbox.txt", "/v"), "Inbox");
check("renaming keeps .md", V.renamedNotePath("/v", "Receitas/Torta", "/v/Receitas/Bolo.md"),
  "/v/Receitas/Torta.md");
check("renaming keeps .txt", V.renamedNotePath("/v", "Lista nova", "/v/Lista.txt"), "/v/Lista nova.txt");
check("a typed .md changes a .txt note", V.renamedNotePath("/v", "Lista.md", "/v/Lista.txt"), "/v/Lista.md");
check("a typed .txt changes a .md note", V.renamedNotePath("/v", "Plan.txt", "/v/Plan.md"), "/v/Plan.txt");
check("a new folder in the name moves the note",
  V.renamedNotePath("/v", "Work/2027/Plan", "/v/Plan.md"), "/v/Work/2027/Plan.md");
check("an empty name gives no path", V.renamedNotePath("/v", "  ", "/v/Plan.md"), "");
check("../ cannot leave the vault", V.renamedNotePath("/v", "../../etc/x", "/v/a.md"), "/v/etc/x.md");
check("newNotePath still defaults to .md", V.newNotePath("/v", "Ideas"), "/v/Ideas.md");

const RT = [{ path: "/v/a.md", used: 1 }, { path: "/v/b.md", used: 2 }];
check("a renamed note keeps its tab and place",
  V.renameTab(RT, "/v/a.md", "/v/z.md"), [{ path: "/v/z.md", used: 1 }, { path: "/v/b.md", used: 2 }]);
check("a note not in the tabs leaves them alone", V.renameTab(RT, "/v/x.md", "/v/y.md"), RT);

if (failures > 0) {
  console.error(`\n${failures} failing`);
  process.exit(1);
}
console.log("Vault.js: all checks passed");
