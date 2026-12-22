// Drives the embedded Godot web build. The demo reads `?url=` on startup and
// exposes `window.godotMmlLoad(url)` once the engine is running, so switching
// avatars doesn't reload the engine.
(() => {
	const frame = document.getElementById("demo-frame");
	const poster = document.getElementById("demo-poster");
	const launchBtn = document.getElementById("demo-launch");
	const shareLink = document.getElementById("share-link");
	const examples = document.querySelectorAll(".example");
	const form = document.getElementById("custom-form");
	const input = document.getElementById("custom-url");

	let launched = false;
	let pendingUrl = null;
	let pollTimer = null;

	function resolve(button) {
		const url = button.dataset.url;
		// Example documents hosted alongside this page need an absolute URL,
		// because the engine resolves relative paths against res://.
		return "relative" in button.dataset ? new URL(url, window.location.href).href : url;
	}

	function demoHref(url) {
		return url ? `demo/index.html?url=${encodeURIComponent(url)}` : "demo/index.html";
	}

	function launch(url) {
		launched = true;
		poster.hidden = true;
		frame.hidden = false;
		frame.src = demoHref(url);
		frame.focus();
	}

	function bridge() {
		try {
			return frame.contentWindow && frame.contentWindow.godotMmlLoad;
		} catch {
			return null;
		}
	}

	function flushPending() {
		const load = bridge();
		if (!load || pendingUrl === null) return;
		load(pendingUrl);
		pendingUrl = null;
		clearInterval(pollTimer);
		pollTimer = null;
	}

	function load(url) {
		shareLink.href = demoHref(url);
		if (!launched) {
			launch(url);
			return;
		}
		pendingUrl = url;
		flushPending();
		// The engine may still be booting; deliver once the bridge exists.
		if (pendingUrl !== null && pollTimer === null) {
			pollTimer = setInterval(flushPending, 250);
		}
	}

	function setActive(button) {
		examples.forEach((b) => b.classList.toggle("active", b === button));
	}

	launchBtn.addEventListener("click", () => {
		const url = new URLSearchParams(window.location.search).get("url");
		launch(url);
		if (!url) setActive(examples[0]);
	});

	examples.forEach((button) => {
		button.addEventListener("click", () => {
			setActive(button);
			load(resolve(button));
			document.getElementById("demo").scrollIntoView({ behavior: "smooth", block: "start" });
		});
	});

	form.addEventListener("submit", (event) => {
		event.preventDefault();
		const url = input.value.trim();
		if (!url) return;
		setActive(null);
		load(url);
	});
})();
