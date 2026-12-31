import argparse
import os
from pathlib import Path

import results
import scores
import sites
import wpt

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description="Прогон тестов движка на программе для ПК")
    commands = parser.add_subparsers(dest="command", required=True)
    for kind in wpt.KINDS:
        command = commands.add_parser(kind)
        command.add_argument("prefixes", nargs="*")
        command.add_argument("--label", default="last")
        command.add_argument("--processes", type=int, default=2, choices=(1, 2))
        command.add_argument("--binary", default=ROOT / "build/host/release/matterhorn-tests")
        command.add_argument("--resume", action="store_true")
        command.add_argument("--background", action="store_true")
        command.add_argument("--media", action="store_true", help="подставной проигрыватель вместо отсутствующего на ПК")
    score = commands.add_parser("scores")
    score.add_argument("--label", default="last")
    score.add_argument("--binary", default=ROOT / "build/host/release/matterhorn-tests")
    record = commands.add_parser("record")
    record.add_argument("filters", nargs="*")
    record.add_argument("--again", action="store_true")
    pages = commands.add_parser("sites")
    pages.add_argument("filters", nargs="*")
    pages.add_argument("--label", default="last")
    pages.add_argument("--binary", default=ROOT / "build/host/release/matterhorn-tests")
    pages.add_argument("--fresh", action="store_true")
    pages.add_argument("--processes", type=int, default=2)
    report = commands.add_parser("report")
    report.add_argument("suite")
    report.add_argument("label", nargs="?", default="last")
    report.add_argument("--depth", type=int, default=1)
    view = commands.add_parser("view")
    view.add_argument("test")
    view.add_argument("output")
    view.add_argument("--binary", default=ROOT / "build/host/release/matterhorn-tests")
    compare = commands.add_parser("compare")
    compare.add_argument("suite")
    compare.add_argument("before")
    compare.add_argument("after")
    options = parser.parse_args()

    if options.command in wpt.KINDS:
        wpt.enter(options.command)
        wpt.run(options.command, options.prefixes, Path(options.binary).resolve(), options.label, options.processes, options.resume, options.background, ["media virtual"] if options.media else ())
    elif options.command == "scores":
        scores.run(Path(options.binary).resolve(), options.label)
    elif options.command == "record":
        sites.record(options.filters, options.again)
    elif options.command == "sites":
        if not sites.share(options.processes):
            sites.enter()
            sites.check(options.filters, Path(options.binary).resolve(), options.label, options.fresh)
        if not os.environ.get(sites.PART):
            sites.report(options.label)
    elif options.command == "view":
        wpt.enter(options.command)
        wpt.view(options.test, Path(options.binary).resolve(), options.output)
    elif options.command == "report":
        results.show(results.read(options.suite, options.label), options.depth)
    else:
        worse, better = results.compare(results.read(options.suite, options.before), results.read(options.suite, options.after))
        for test, name, old, new in worse:
            print("%s | %s | %s -> %s" % (test, name, old, new))
        print("стало лучше: %d, стало хуже: %d" % (better, len(worse)))
        raise SystemExit(1 if worse else 0)


main()
