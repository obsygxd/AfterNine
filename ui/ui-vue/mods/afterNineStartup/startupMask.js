(() => {
  const root = document.documentElement
  const marker = "after-nine-starting"
  if (root.classList.contains("after-nine-main-active") || root.classList.contains(marker)) return

  const style = document.createElement("style")
  style.textContent = `
    html.after-nine-starting .mainmenu-container { visibility: hidden; }
    html.after-nine-starting:has(.mainmenu-container) body::after {
      content: "AfterNine DEMO";
      position: fixed;
      inset: 0;
      z-index: 9700;
      pointer-events: none;
      display: grid;
      place-items: center;
      color: #ffd270;
      font: 700 clamp(20px, 4vw, 48px)/1 Arial, sans-serif;
      background: radial-gradient(ellipse at 68% 47%, #283741, #11181e 61%, #090c0f 90%);
    }
  `
  document.head.append(style)
  root.classList.add(marker)

  let menuTimer
  const observer = new MutationObserver(sync)
  const fallback = setTimeout(clear, 18000)
  observer.observe(root, { subtree: true, childList: true, attributes: true, attributeFilter: ["class"] })
  sync()

  function sync() {
    if (!root.classList.contains(marker) || root.classList.contains("after-nine-main-active")) {
      clear()
    } else if (!menuTimer && document.querySelector(".mainmenu-container")) {
      menuTimer = setTimeout(clear, 4500)
    }
  }

  function clear() {
    observer.disconnect()
    clearTimeout(fallback)
    clearTimeout(menuTimer)
    root.classList.remove(marker)
    style.remove()
  }
})()
