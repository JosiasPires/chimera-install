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
      { text: "Installation", link: "/installation" },
      { text: "Desktop", link: "/desktop" },
      { text: "Packages", link: "/packages" },
      { text: "Verification", link: "/verification" },
      { text: "Troubleshooting", link: "/troubleshooting" },
      {
        text: "GitHub Wiki",
        link: "https://github.com/JosiasPires/chimera-install/wiki",
      },
    ],
    // same page names and order as the GitHub wiki sidebar
    sidebar: [
      {
        text: "chimera-install",
        items: [
          { text: "Home", link: "/" },
          { text: "Installation", link: "/installation" },
          { text: "Answer files", link: "/answer-files" },
          { text: "Disk and encryption", link: "/disk-and-encryption" },
          { text: "Boot and initramfs", link: "/boot-and-initramfs" },
          { text: "Desktop (charawc)", link: "/desktop" },
          { text: "System and services", link: "/system-and-services" },
          { text: "Packages", link: "/packages" },
          { text: "Verification", link: "/verification" },
          { text: "Troubleshooting", link: "/troubleshooting" },
          { text: "FAQ", link: "/faq" },
          {
            text: "Repository and packages",
            link: "/repository-and-packages",
          },
          { text: "Credits", link: "/credits" },
        ],
      },
      {
        text: "Links",
        items: [
          {
            text: "GitHub wiki",
            link: "https://github.com/JosiasPires/chimera-install/wiki",
          },
          {
            text: "Package downloads",
            link: "https://josiaspires.github.io/chimera-install/apk/extra/x86_64/",
          },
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
