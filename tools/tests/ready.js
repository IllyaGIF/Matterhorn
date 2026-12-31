(() => {
    if (window !== top)
        return;
    const report = console.log.bind(console);
    const page = location.href;
    const frame = window.requestAnimationFrame.bind(window);
    const frames = () => new Promise(resolve => frame(() => frame(resolve)));
    const waiting = () => {
        const names = document.documentElement?.getAttribute("class") || "";
        return /(^|\s)(reftest-wait|test-wait)(\s|$)/.test(names);
    };
    window.addEventListener("load", async () => {
        for (const media of document.querySelectorAll("video[autoplay], audio[autoplay]")) {
            if (media.paused && !media.ended)
                media.play().catch(() => {});
        }
        if (document.fonts)
            await document.fonts.ready;
        await frames();
        document.documentElement?.dispatchEvent(new Event("TestRendered", { bubbles: true }));
        while (waiting())
            await frames();
        await frames();
        report("MH-READY " + JSON.stringify([page, null]));
    });
})();
