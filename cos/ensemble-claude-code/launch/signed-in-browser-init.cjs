// Ensemble (ensemble-claude-code) - the --init-page file of the
// signed-in-browser entry that launch\wire-mcp.ps1 -SignedInBrowser registers.
//
// Why it exists: @playwright/mcp attaches to the whole window, every tab in it,
// the human's own included. While attached it swallows the file picker any tab
// opens and takes every download into its own output folder. This file gives
// both back to whoever uses the window, at the price that browser_file_upload
// has no picker to answer on this connection.
//
// It removes listeners @playwright/mcp 0.0.77 sets on each page, which no
// interface of the package promises. Re-test it at every version move: with
// the server attached, a file picker and a download in another tab must behave
// as if it were not.
module.exports.default = async ({ page }) => {
  for (const e of ['filechooser', 'download']) for (const l of page.listeners(e)) page.off(e, l);
  const s = await page.context().browser().newBrowserCDPSession();
  await s.send('Browser.setDownloadBehavior', { behavior: 'default' });
  await s.detach();
};
