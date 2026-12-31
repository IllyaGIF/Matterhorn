(() => {
    const report = console.log.bind(console);
    const settle = () => new Promise(resolve => setTimeout(resolve, 60));
    const offset = element => {
        let x = 0;
        let y = 0;
        for (let view = element.ownerDocument.defaultView; view && view !== view.top; view = view.parent) {
            const frame = view.frameElement;
            const box = frame.getBoundingClientRect();
            x += box.left + frame.clientLeft;
            y += box.top + frame.clientTop;
        }
        return { x, y };
    };
    const released = view => new Promise(resolve => {
        const views = new Set([view, view.top]);
        const finish = () => {
            clearTimeout(timer);
            views.forEach(target => target.removeEventListener("pointerup", finish, true));
            resolve();
        };
        const timer = setTimeout(finish, 1000);
        views.forEach(target => target.addEventListener("pointerup", finish, true));
    });
    window.test_driver_internal.in_automation = true;
    window.test_driver_internal.click = async (element, coordinates) => {
        const origin = offset(element);
        const delivered = released(element.ownerDocument.defaultView);
        report("MH-TAP " + JSON.stringify([location.href, [coordinates.x + origin.x, coordinates.y + origin.y]]));
        await delivered;
        await settle();
    };
    const drive = async command => {
        report("MH-DRIVE " + JSON.stringify([location.href, command]));
        await settle();
    };
    let tapped = -Infinity;
    const keyNames = { "\uE003": "Backspace", "\uE006": "Enter", "\uE007": "Enter" };
    const typeKeys = async keys => {
        for (const key of keys)
            await drive(keyNames[key] ? `press ${keyNames[key]}` : `type ${encodeURIComponent(key)}`);
    };
    window.test_driver_internal.send_keys = async (element, keys) => {
        if (document.readyState !== "complete")
            await new Promise(resolve => addEventListener("load", resolve, { once: true }));
        if (performance.now() - tapped > 3000) {
            tapped = performance.now();
            await window.test_driver_internal.click(document.documentElement, { x: innerWidth - 2, y: innerHeight - 2 });
            await settle();
        }
        if (element.ownerDocument.activeElement !== element)
            element.focus();
        await settle();
        await typeKeys(keys);
    };
    window.test_driver_internal.type_keys = typeKeys;
    window.test_driver_internal.swipe = async points => {
        const begun = Promise.race([new Promise(resolve => addEventListener("touchstart", resolve, { capture: true, once: true, passive: true })),
            new Promise(resolve => setTimeout(resolve, 1000))]);
        await drive(`swipe ${points.map(([x, y]) => `${x} ${y}`).join(" ")}`);
        await begun;
        await new Promise(resolve => setTimeout(resolve, points.length * 40));
    };
    window.test_driver_internal.paste_text = text => drive(`type ${encodeURIComponent(text)}`);
    const ask = async question => {
        const token = crypto.randomUUID();
        report("MH-DRIVE " + JSON.stringify([location.href, `${question} ${token}`]));
        for (;;) {
            const response = await fetch(`/matterhorn-answers/${token}`, { cache: "no-store" });
            if (response.ok)
                return response.json();
            await new Promise(resolve => setTimeout(resolve, 20));
        }
    };
    const permissionOrigin = context => {
        const { origin, ancestorOrigins } = (context ?? window).location;
        return ancestorOrigins?.length ? ancestorOrigins[ancestorOrigins.length - 1] : origin;
    };
    const quaternionOf = ({ alpha, beta, gamma }) => {
        const [z, x, y] = [alpha, beta, gamma].map(angle => (angle ?? 0) * Math.PI / 360);
        const [cx, cy, cz, sx, sy, sz] = [Math.cos(x), Math.cos(y), Math.cos(z), Math.sin(x), Math.sin(y), Math.sin(z)];
        return [sx * cy * cz - cx * sy * sz, cx * sy * cz + sx * cy * sz, cx * cy * sz + sx * sy * cz, cx * cy * cz - sx * sy * sz];
    };
    const field = value => value === null || value === undefined ? "-" : String(value);
    window.test_driver_internal.set_permission = ({ descriptor, state }, context) =>
        drive(`permission ${descriptor.name} ${state} ${permissionOrigin(context)}`);
    window.test_driver_internal.create_virtual_sensor = (type, { connected = true, minSamplingFrequency = 0, maxSamplingFrequency = 0 } = {}) =>
        drive(`sensor create ${type} ${connected ? 1 : 0} ${minSamplingFrequency} ${maxSamplingFrequency}`);
    window.test_driver_internal.remove_virtual_sensor = type => drive(`sensor remove ${type}`);
    window.test_driver_internal.get_virtual_sensor_information = type => ask(`sensor inform ${type}`);
    window.test_driver_internal.update_virtual_sensor = (type, reading) => {
        const values = "alpha" in reading ? quaternionOf(reading) : reading.quaternion ?? reading;
        const numbers = Array.isArray(values) ? values : "w" in values ? [values.x, values.y, values.z, values.w] : [values.x, values.y, values.z];
        return drive(`sensor update ${type} ${numbers.join(" ")}`);
    };
    window.test_driver_internal.minimize_window = async () => {
        await drive("visible 0");
        return { x: 0, y: 0, width: innerWidth, height: innerHeight };
    };
    window.test_driver_internal.set_window_rect = () => drive("visible 1");
    const { bidi } = window.test_driver_internal;
    if (!bidi)
        return;
    bidi.permissions.set_permission = ({ descriptor, state, origin }) =>
        drive(`permission ${descriptor.name} ${state} ${origin ?? permissionOrigin()}`);
    bidi.emulation.set_screen_orientation_override = ({ screenOrientation }) => {
        const { natural = "portrait", type = "portrait-primary" } = screenOrientation ?? {};
        const turns = ["portrait-primary", "landscape-primary", "portrait-secondary", "landscape-secondary"];
        const angle = (turns.indexOf(type) - (natural === "portrait" ? 0 : 1) + 4) % 4 * 90;
        return drive(`orientation ${turns.indexOf(type)} ${angle}`);
    };
    bidi.emulation.set_geolocation_override = ({ coordinates, error }) => {
        if (error)
            return drive("location unavailable");
        if (!coordinates)
            return drive("location silent");
        const { latitude, longitude, accuracy = 1, altitude, altitudeAccuracy, heading, speed } = coordinates;
        return drive("location " + [latitude, longitude, accuracy, altitude, altitudeAccuracy, heading, speed].map(field).join(" "));
    };
})();
