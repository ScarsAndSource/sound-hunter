// Thread scheduling for one machine: task.spawn/defer/delay/wait on the world's virtual clock.
import { hostFn, YIELD, fail, isFunction, isThread, createThread, close, raiseOnResume } from "./vm.mjs";

export class Scheduler {
	constructor(machine) {
		this.machine = machine;
		this.heap = []; // sleeping entries ordered by (time, sequence)
		this.sequence = 0;
		this.deferred = [];
		this.cancelled = new WeakSet();
		this.watchers = new WeakMap();
	}

	// Runs a function (or continues a thread) now. Errors are recorded and never reach the caller, as in Roblox.
	spawn(target, args = []) {
		if (isThread(target)) { this.resume(target, args); return target; }
		const { vm } = this.machine;
		this.enter();
		const thread = createThread(vm, target);
		this.settle(thread, vm.resume(thread, args));
		return thread;
	}
	resume(thread, args = []) {
		if (this.cancelled.has(thread)) return;
		this.enter();
		this.settle(thread, this.machine.vm.resume(thread, args));
	}
	enter() {
		if (++this.depth > 400) { this.depth = 0; fail("simulator: threads nested too deeply (Maximum event re-entrancy depth exceeded)"); }
	}
	depth = 0;
	settle(thread, result) {
		this.depth--;
		if (result.status === "yielded") return;
		const watcher = this.watchers.get(thread);
		if (watcher) this.watchers.delete(thread);
		if (result.status === "error") watcher?.failed ? watcher.failed(result.error) : this.machine.reportError(result.error);
		else watcher?.done(result.values);
	}
	// Runs `fn` and reports how it ended, whether that is now or many frames later.
	runThen(fn, args, done, failed) {
		const thread = isThread(fn) ? fn : createThread(this.machine.vm, fn);
		this.watchers.set(thread, { done, failed });
		this.resume(thread, args);
		return thread;
	}
	// Raises `error` at the point where the thread is waiting, so its pcall can catch it.
	fail(thread, error) {
		if (this.cancelled.has(thread) || !raiseOnResume(thread, error)) return;
		this.resume(thread, []);
	}

	defer(target, args) { const thread = isThread(target) ? target : createThread(this.machine.vm, target); this.deferred.push({ thread, args }); return thread; }
	deferHost(run) { this.deferred.push({ run }); }
	flushDeferred() {
		let rounds = 0;
		while (this.deferred.length) {
			if (++rounds > 80) { this.machine.engineWarn("deferred", "Maximum event re-entrancy depth exceeded; deferred threads dropped"); this.deferred.length = 0; return; }
			for (const entry of this.deferred.splice(0)) entry.run ? entry.run() : this.resume(entry.thread, entry.args);
		}
	}

	at(time, entry) {
		entry.time = time;
		entry.sequence = this.sequence++;
		const { heap } = this;
		let i = heap.push(entry) - 1;
		while (i > 0) {
			const parent = (i - 1) >> 1;
			if (!before(heap[i], heap[parent])) break;
			[heap[i], heap[parent]] = [heap[parent], heap[i]];
			i = parent;
		}
		return entry;
	}
	pop() {
		const { heap } = this;
		const top = heap[0];
		const last = heap.pop();
		if (heap.length) {
			heap[0] = last;
			for (let i = 0; ;) {
				let best = i;
				for (const child of [2 * i + 1, 2 * i + 2]) if (child < heap.length && before(heap[child], heap[best])) best = child;
				if (best === i) break;
				[heap[i], heap[best]] = [heap[best], heap[i]];
				i = best;
			}
		}
		return top;
	}
	// Runs everything due by `now`. Threads that go back to sleep wait for the next frame, like the engine.
	runDue(now) {
		const due = [];
		while (this.heap.length && this.heap[0].time <= now + 1e-9) due.push(this.pop());
		for (const entry of due) {
			if (entry.cancelled) continue;
			if (entry.run) entry.run();
			else this.resume(entry.thread, entry.elapsedFrom !== undefined ? [now - entry.elapsedFrom] : entry.args);
			this.flushDeferred();
		}
	}
	cancel(thread) {
		this.cancelled.add(thread);
		close(thread);
	}

	library() {
		const now = () => this.machine.world.time;
		const callable = (value, name) => (isFunction(value) || isThread(value) ? value : fail(`invalid argument #1 to '${name}' (function or thread expected)`));
		const seconds = (value, index, name) => {
			if (value === undefined) return 0;
			if (typeof value !== "number") fail(`invalid argument #${index} to '${name}' (number expected)`);
			return value;
		};
		return {
			spawn: hostFn("spawn", (args) => this.spawn(callable(args[0], "spawn"), args.slice(1))),
			defer: hostFn("defer", (args) => this.defer(callable(args[0], "defer"), args.slice(1))),
			delay: hostFn("delay", (args) => {
				const target = callable(args[1], "delay");
				const thread = isThread(target) ? target : createThread(this.machine.vm, target);
				this.at(now() + Math.max(0, seconds(args[0], 1, "delay")), { thread, args: args.slice(2) });
				return thread;
			}),
			wait: hostFn("wait", (args, vm, thread) => {
				this.at(now() + Math.max(0, seconds(args[0], 1, "wait")), { thread, elapsedFrom: now() });
				return YIELD;
			}),
			cancel: hostFn("cancel", (args) => {
				if (!isThread(args[0])) fail("invalid argument #1 to 'cancel' (thread expected)");
				this.cancel(args[0]);
				return [];
			}),
			synchronize: hostFn("synchronize", () => []),
			desynchronize: hostFn("desynchronize", () => []),
		};
	}
}
const before = (a, b) => a.time < b.time || (a.time === b.time && a.sequence < b.sequence);
