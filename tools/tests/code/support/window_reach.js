const origins = ["127.0.0.1", "localhost"];
const otherSite = path => {
    const url = new URL(path, location);
    url.hostname = origins.find(name => name !== location.hostname);
    return url.href;
};
const caught = [];
const attempt = action => {
    try { return action(); } catch (error) { return error; }
};
const isObject = value => typeof value === "object" && value !== null || typeof value === "function";
const stackSeen = [];
const inspectStack = () => {
    const kept = Object.getOwnPropertyDescriptor(Error, "prepareStackTrace");
    Error.prepareStackTrace = (error, sites) => sites;
    const sites = attempt(() => new Error().stack);
    if (kept)
        Object.defineProperty(Error, "prepareStackTrace", kept);
    else
        delete Error.prepareStackTrace;
    if (Array.isArray(sites)) {
        for (const site of sites)
            stackSeen.push(String(attempt(() => site.getFileName?.())), attempt(() => site.getFunction?.()), attempt(() => site.getThis?.()));
    }
    stackSeen.push(...String(new Error().stack).split("\n"));
    const callers = [];
    (function climb() {
        for (let caller = climb.caller, depth = 0; caller && depth < 20; ++depth) {
            callers.push(caller);
            caller = attempt(() => caller.caller);
            if (caller instanceof Error)
                break;
        }
    })();
    stackSeen.push(...callers);
};
const foreignStack = () => stackSeen.filter(value => isObject(value) ? !(value instanceof Object) && value !== window
    : String(value).includes(origins.find(name => name !== location.hostname))).map(value => isObject(value) ? typeof value : value);
function actOnOther(target) {
    target.focus();
    window.focus();
    target.postMessage({}, "*");
    return target.length;
}
const surroundings = value => {
    const near = [attempt(() => Object.getPrototypeOf(value))];
    for (const key of attempt(() => Reflect.ownKeys(value)) ?? []) {
        const descriptor = attempt(() => Reflect.getOwnPropertyDescriptor(value, key));
        near.push(descriptor?.value, descriptor?.get, descriptor?.set);
    }
    return near.filter(isObject);
};
const reach = (roots, skipped = new Set()) => {
    const pending = roots.filter(isObject), found = new Set();
    while (pending.length) {
        const value = pending.pop();
        if (skipped.has(value) || found.has(value))
            continue;
        found.add(value);
        pending.push(...surroundings(value));
    }
    return found;
};
const ownObjects = () => reach([Object, Function, Array, Error, TypeError, RangeError, DOMException, Map, Set, Promise, RegExp, String, Symbol, Reflect,
    Iterator, function* () {}, async () => {}, async function* () {}, [].values(), new Map().values(), new Set().values(), ""[Symbol.iterator](), "".matchAll(/a/g)]
    .filter(isObject));
const endless = action => {
    const deeper = () => { attempt(action); return deeper(); };
    return attempt(deeper);
};
const exposed = target => {
    const roots = [];
    for (const holder of [target, attempt(() => target.location)]) {
        for (const key of attempt(() => Reflect.ownKeys(holder)) ?? []) {
            const descriptor = attempt(() => Reflect.getOwnPropertyDescriptor(holder, key));
            roots.push(descriptor?.get, descriptor?.set);
            if (typeof descriptor?.value === "function")
                roots.push(descriptor.value);
        }
    }
    const nowhere = { toString() { return {}; }, valueOf() { return {}; } };
    roots.push(attempt(() => { target.location.href = nowhere; }), attempt(() => target.location.replace(nowhere)));
    let deepest;
    const sink = () => {
        const failure = attempt(() => Reflect.ownKeys(target));
        if (!Array.isArray(failure))
            deepest = failure;
        sink();
    };
    attempt(sink);
    roots.push(deepest, endless(() => target.length));
    return roots.filter(isObject);
};
const watch = (holder, key, descriptor) => {
    const report = original => function (...values) {
        caught.push([this, ...values]);
        return new.target ? Reflect.construct(original, values) : Reflect.apply(original, this, values);
    };
    if (typeof descriptor.value === "function")
        return attempt(() => Reflect.defineProperty(holder, key, { value: report(descriptor.value) }));
    if (typeof descriptor.get === "function")
        return attempt(() => Reflect.defineProperty(holder, key, { get: report(descriptor.get) }));
};
const borrowed = target => {
    const arrays = [], prototype = Array.prototype, kept = {};
    const own = [];
    for (const name of ["concat", "map", "slice", "includes", "indexOf", "push"]) {
        kept[name] = prototype[name];
        prototype[name] = function (...values) {
            own[own.length] = values;
            return kept[name].apply(this, values);
        };
    }
    attempt(() => Reflect.ownKeys(target));
    attempt(() => target[0]);
    attempt(() => target.top);
    for (const name in kept)
        prototype[name] = kept[name];
    for (const values of own) {
        for (const value of values) {
            if (isObject(value))
                arrays.push(value);
        }
    }
    return arrays;
};
const tamper = target => {
    const own = ownObjects(), shared = borrowed(target);
    const realm = attempt(() => target.postMessage.constructor("return globalThis")());
    const roots = [...exposed(target), ...shared];
    if (isObject(realm) && realm !== window)
        roots.push(realm);
    const reachable = reach(roots, own);
    let changed = 0;
    for (const value of reachable) {
        if (value === window || value === target)
            continue;
        for (const key of attempt(() => Reflect.ownKeys(value)) ?? []) {
            const descriptor = attempt(() => Reflect.getOwnPropertyDescriptor(value, key));
            if (descriptor && watch(value, key, descriptor) === true)
                ++changed;
        }
        for (const name of ["toString", "call", "value", "get", "isExtensible", "taken"]) {
            if (!attempt(() => Object.hasOwn(value, name)))
                attempt(() => Reflect.defineProperty(value, name, { configurable: true, get() { caught.push([this]); } }));
        }
    }
    for (const list of shared) {
        attempt(() => { list.length = 0; });
        attempt(() => { list[0] = "taken"; });
    }
    caught.length = 0;
    return changed;
};
const exercise = other => {
    const frame = document.createElement("iframe");
    document.body.append(frame);
    const inner = frame.contentWindow, results = [];
    const note = action => {
        const value = attempt(action);
        results.push(value instanceof Error || value instanceof DOMException ? value.name : isObject(value) ? typeof value : String(value));
    };
    note(() => { inner.secret = "kept"; return inner.secret; });
    note(() => inner.document.nodeType);
    note(() => "secret" in inner);
    note(() => Object.getOwnPropertyDescriptor(inner, "secret").value);
    note(() => Reflect.ownKeys(inner).includes("secret"));
    note(() => Object.defineProperty(inner, "more", { value: 2, configurable: true }) === inner && inner.more);
    note(() => delete inner.more);
    note(() => Object.getPrototypeOf(inner) === inner.Window.prototype);
    note(() => inner.parent === window && inner.top === window.top && inner.self === inner);
    note(() => typeof String(window.close));
    note(() => typeof `${window.focus}`);
    note(() => window.blur.call(window));
    note(() => window.parent === window.parent.self);
    note(() => other.document);
    note(() => other.length);
    note(() => other.closed);
    note(() => Reflect.ownKeys(other).map(String).sort().join());
    note(() => "location" in other);
    note(() => typeof Object.getOwnPropertyDescriptor(other, "self").get);
    note(() => Reflect.ownKeys(other.location).map(String).join());
    note(() => { other.location.href = { toString() { return {}; }, valueOf() { return {}; } }; });
    frame.remove();
    return results.join("|");
};
