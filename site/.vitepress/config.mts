import { defineConfig } from "vitepress";

// A project page on GitHub Pages lives under /<repository>/, a user page at the
// root. The workflow passes DOCS_BASE=/<repository>/ so nothing here is
// hardcoded to one repository name.
const base = process.env.DOCS_BASE ?? "/";
const repo = process.env.DOCS_REPO ?? "https://github.com/";

export default defineConfig({
  title: "chimera-install",
  description:
    "Chimera Linux with EFISTUB, a Unified Kernel Image, booster and a small Wayland desktop",
  base,
  outDir: "../build/site",
  cleanUrls: true,
  // the template behind packages.md; VitePress would otherwise publish it as a
  // page of its own, with the {{PACKAGES}} placeholder and no frontmatter
  srcExclude: ["_packages.template.md"],
  lastUpdated: true,
  head: [["meta", { name: "theme-color", content: "#282828" }]],

  themeConfig: {
    nav: [
      { text: "Overview", link: "/" },
      { text: "Install", link: "/install" },
      { text: "Wayland stack", link: "/stack" },
      { text: "Packages", link: "/packages" },
      { text: "Verification", link: "/verification" },
      { text: "Notes", link: "/faq" },
    ],
    sidebar: [
      {
        text: "Guide",
        items: [
          { text: "Overview", link: "/" },
          { text: "Install", link: "/install" },
          { text: "Wayland stack", link: "/stack" },
          { text: "Packages", link: "/packages" },
        ],
      },
      {
        text: "Reference",
        items: [
          { text: "Verification", link: "/verification" },
          { text: "Notes and FAQ", link: "/faq" },
        ],
      },
    ],
    socialLinks: [{ icon: "github", link: repo }],
    search: { provider: "local" },
    editLink: {
      pattern: `${repo.replace(/\/$/, "")}/edit/main/site/:path`,
      text: "Edit this page",
    },
    footer: {
      message: "Free software, BSD-2-Clause licensed.",
      copyright:
        "Built from the same repository the installer lives in, so the site cannot document a version that does not exist.",
    },
    docFooter: { prev: "Previous", next: "Next" },
    outline: { level: [2, 3], label: "On this page" },
    returnToTopLabel: "Back to top",
    darkModeSwitchLabel: "Appearance",
    lightModeSwitchTitle: "Switch to light",
    darkModeSwitchTitle: "Switch to dark",
  },
});
