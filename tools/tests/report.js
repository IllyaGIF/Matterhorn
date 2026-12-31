(() => {
    const report = console.log.bind(console);
    const page = location.href;
    if (window !== top || window.opener)
        return;
    const names = ["PASS", "FAIL", "TIMEOUT", "NOTRUN", "PRECONDITION_FAILED"];
    const send = (kind, value) => report("MH-" + kind + " " + JSON.stringify([page, value]));
    setup({ output: false });
    add_result_callback(test => {
        const failed = test.status !== 0;
        send("RESULT", [test.name, names[test.status], failed && test.message ? String(test.message).slice(0, 300) : ""]);
    });
    add_completion_callback((tests, harness) => {
        send("DONE", [["OK", "ERROR", "TIMEOUT", "PRECONDITION_FAILED"][harness.status], harness.message ? String(harness.message).slice(0, 300) : ""]);
    });
})();
