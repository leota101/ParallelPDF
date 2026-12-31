(() => {
  // Zotero loads the pane script before inserting its XHTML fragment.
  const mount = () => {
    const host=document.getElementById("parallelpdf-inline");
    if(!host || !Zotero.ParallelPDFPreferences) return false;
    if (!host.dataset.ready) {
      Zotero.ParallelPDFPreferences.mount(host);
      host.dataset.ready="true";
    }
    return true;
  };
  if(!mount()) {
    const watch=new MutationObserver(()=>{if(mount()) watch.disconnect();});
    watch.observe(document.documentElement,{childList:true,subtree:true});
    window.addEventListener("unload",()=>watch.disconnect(),{once:true});
  }
})();
