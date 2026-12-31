import contextlib
import fcntl
import time

import results

COUNT = 4
told = False


def attempt(name, mode):
    file = open(results.STORE / name, "a")
    try:
        fcntl.flock(file, mode | fcntl.LOCK_NB)
        return file
    except BlockingIOError:
        file.close()
        return None


@contextlib.contextmanager
def urgent(background):
    if background:
        yield
        return
    with open(results.STORE / "urgent.lock", "a") as file:
        fcntl.flock(file, fcntl.LOCK_SH)
        yield


def wait_until_allowed(background):
    while background:
        file = attempt("urgent.lock", fcntl.LOCK_EX)
        if file:
            file.close()
            return
        time.sleep(0.5)


def free_slot():
    for index in range(COUNT):
        file = attempt("slot%d.lock" % index, fcntl.LOCK_EX)
        if file:
            return file


def take(background):
    begin = time.monotonic()

    def waiting():
        global told
        if not told and time.monotonic() - begin > 10:
            print("все %d места для браузера заняты другими прогонами, жду очереди" % COUNT, flush=True)
            told = True
        time.sleep(0.1)

    if background:
        while True:
            wait_until_allowed(background)
            file = free_slot()
            if file:
                return file
            waiting()
    with open(results.STORE / "queue.lock", "a") as queue:
        while True:
            try:
                fcntl.flock(queue, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                waiting()
        while True:
            file = free_slot()
            if file:
                return file
            waiting()


@contextlib.contextmanager
def slot(background):
    with take(background):
        yield
