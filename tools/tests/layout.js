(() => {
    if (window !== top)
        return;
    const shift = recordedTime - Date.now();
    const NativeDate = Date;
    const now = () => NativeDate.now() + shift;
    window.Date = new Proxy(NativeDate, {
        construct: (target, values, constructor) => Reflect.construct(target, values.length ? values : [now()], constructor),
        apply: () => new NativeDate(now()).toString(),
        get: (target, name) => name === "now" ? now : Reflect.get(target, name)
    });
    NativeDate.prototype.constructor = window.Date;
    const report = console.log.bind(console);
    const wait = window.setTimeout.bind(window);
    const stringify = JSON.stringify;
    const errors = [];
    const note = text => {
        if (errors.length < 40)
            errors.push(String(text).slice(0, 300));
    };
    window.addEventListener("error", event => {
        if (event instanceof ErrorEvent)
            note(`${event.message} @ ${String(event.filename).slice(-60)}:${event.lineno}:${event.colno}`);
    }, true);
    window.addEventListener("unhandledrejection", event => note(`promise: ${event.reason?.message ?? event.reason}`));
    const visible = (element, style, box) => box.width > 0 && box.height > 0 && style.visibility === "visible" && Number(style.opacity) > 0;
    const measure = () => {
        const items = [];
        const add = (key, element, text) => {
            const box = element.getBoundingClientRect();
            const style = getComputedStyle(element);
            if (element.checkVisibility?.() === false || !visible(element, style, box))
                return;
            const item = [key, box.left + scrollX, box.top + scrollY, box.width, box.height].map(value => typeof value === "number" ? Math.round(value * 10) / 10 : value);
            if (text)
                item.push([style.fontSize, style.fontWeight, style.lineHeight, style.color, style.textAlign, style.fontFamily.slice(0, 60)]);
            items.push(item);
        };
        for (const element of document.body?.querySelectorAll("*") ?? []) {
            if (items.length >= 1500)
                break;
            const tag = element.localName;
            if (tag === "script" || tag === "style" || tag === "noscript" || tag === "template")
                continue;
            if (tag === "img" || tag === "video" || tag === "canvas" || tag === "svg" || tag === "iframe") {
                const source = tag === "img" ? element.currentSrc || element.src : element.getAttribute("src") || element.getAttribute("class") || element.id || "";
                add(`<${tag}> ${String(source).split("?")[0].slice(-70)}`, element, false);
                continue;
            }
            let text = "";
            for (let node = element.firstChild; node; node = node.nextSibling) {
                if (node.nodeType === 3)
                    text += node.data;
            }
            text = text.replace(/\s+/g, " ").trim();
            if (text)
                add(`${tag} ${text.slice(0, 60)}`, element, true);
        }
        return items;
    };
    let sent = false;
    const send = state => {
        if (sent)
            return;
        sent = true;
        const text = stringify({ state, title: document.title, address: location.href, errors, items: measure(),
            size: [document.documentElement.scrollWidth, document.documentElement.scrollHeight], count: document.getElementsByTagName("*").length });
        const length = 60000;
        const total = Math.ceil(text.length / length);
        for (let index = 0; index < total; ++index)
            report("MH-SITE " + stringify([null, [index, total, text.slice(index * length, (index + 1) * length)]]));
    };
    window.addEventListener("load", () => wait(() => send("load"), 2500));
    wait(() => send("limit"), 14000);
})();
