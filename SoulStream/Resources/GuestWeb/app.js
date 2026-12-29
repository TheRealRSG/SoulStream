(() => {
  const statusEl = document.getElementById("status");
  const nameCard = document.getElementById("name-card");
  const waitCard = document.getElementById("wait-card");
  const player = document.getElementById("player");
  const searchCard = document.getElementById("search-card");
  const queueCard = document.getElementById("queue-card");
  const guestName = document.getElementById("guest-name");
  const queryEl = document.getElementById("query");
  const resultsEl = document.getElementById("results");
  const queueEl = document.getElementById("queue");
  const artworkEl = document.getElementById("artwork");
  const titleEl = document.getElementById("title");
  const artistEl = document.getElementById("artist");
  const controls = document.getElementById("controls");
  const playPause = document.getElementById("play-pause");

  const storedName = localStorage.getItem("soulstream.guestName") || "";
  guestName.value = storedName;

  async function api(path, options = {}) {
    const response = await fetch(path, {
      credentials: "same-origin",
      headers: { "Content-Type": "application/json", ...(options.headers || {}) },
      ...options
    });
    const contentType = response.headers.get("content-type") || "";
    const payload = contentType.includes("application/json") ? await response.json() : null;
    if (!response.ok) {
      const error = new Error((payload && payload.error) || "Request failed");
      error.status = response.status;
      throw error;
    }
    return payload;
  }

  function show(el, visible) {
    el.classList.toggle("hidden", !visible);
  }

  function artworkURL(track) {
    if (!track || !track.hasArtwork) return "";
    return "/api/artwork/" + encodeURIComponent(track.id);
  }

  function renderSession(session) {
    statusEl.textContent = session.message || ("Connected to " + session.hostName);
    const pending = session.status === "pending";
    const approved = session.status === "approved";
    show(nameCard, session.status !== "rejected" && session.status !== "ended");
    show(waitCard, pending);
    show(player, approved);
    show(searchCard, approved);
    show(queueCard, approved);

    if (!approved) return;

    const now = session.nowPlaying;
    titleEl.textContent = now ? now.title : "Nothing playing";
    artistEl.textContent = now && now.artist ? now.artist : "";
    const art = artworkURL(now);
    if (art) {
      artworkEl.src = art;
      artworkEl.style.visibility = "visible";
    } else {
      artworkEl.removeAttribute("src");
      artworkEl.style.visibility = "hidden";
    }
    playPause.textContent = session.isPlaying ? "Pause" : "Play";
    show(controls, !!session.allowsGuestControls);

    queueEl.innerHTML = "";
    (session.queue || []).forEach((track, index) => {
      const item = document.createElement("li");
      if (index === session.currentIndex) item.classList.add("current");
      item.innerHTML = "<div class='meta'><strong></strong><span></span></div>";
      item.querySelector("strong").textContent = track.title;
      item.querySelector("span").textContent = track.artist || "";
      queueEl.appendChild(item);
    });
  }

  function renderResults(tracks) {
    resultsEl.innerHTML = "";
    tracks.forEach((track) => {
      const item = document.createElement("li");
      item.innerHTML = "<div class='meta'><strong></strong><span></span></div><div class='actions'></div>";
      item.querySelector("strong").textContent = track.title;
      item.querySelector("span").textContent = [track.artist, track.albumName].filter(Boolean).join(" · ");
      const playNext = document.createElement("button");
      playNext.type = "button";
      playNext.textContent = "Play Next";
      playNext.addEventListener("click", () => enqueue(track.id, true));
      const queue = document.createElement("button");
      queue.type = "button";
      queue.className = "secondary";
      queue.textContent = "Add to Queue";
      queue.addEventListener("click", () => enqueue(track.id, false));
      item.querySelector(".actions").append(playNext, queue);
      resultsEl.appendChild(item);
    });
  }

  async function refresh() {
    try {
      const session = await api("/api/session");
      renderSession(session);
    } catch (error) {
      statusEl.textContent = error.message || "Could not reach the host iPhone.";
    }
  }

  async function join() {
    const name = guestName.value.trim();
    localStorage.setItem("soulstream.guestName", name);
    try {
      const session = await api("/api/join", {
        method: "POST",
        body: JSON.stringify({ name: name || null })
      });
      renderSession(session);
    } catch (error) {
      statusEl.textContent = error.message;
    }
  }

  async function search() {
    const query = queryEl.value.trim();
    if (!query) return;
    try {
      const payload = await api("/api/search?q=" + encodeURIComponent(query));
      renderResults(payload.tracks || []);
    } catch (error) {
      statusEl.textContent = error.message;
    }
  }

  async function enqueue(trackID, playNext) {
    try {
      await api("/api/enqueue", {
        method: "POST",
        body: JSON.stringify({ trackID: trackID, playNext: playNext })
      });
      statusEl.textContent = playNext ? "Playing next." : "Added to the queue.";
      await refresh();
    } catch (error) {
      statusEl.textContent = error.message;
    }
  }

  document.getElementById("save-name").addEventListener("click", join);
  document.getElementById("search-button").addEventListener("click", search);
  queryEl.addEventListener("keydown", (event) => {
    if (event.key === "Enter") search();
  });
  controls.addEventListener("click", async (event) => {
    const command = event.target && event.target.getAttribute("data-command");
    if (!command) return;
    try {
      await api("/api/playback", {
        method: "POST",
        body: JSON.stringify({ command: command })
      });
      await refresh();
    } catch (error) {
      statusEl.textContent = error.message;
    }
  });

  if (storedName) {
    join();
  } else {
    refresh();
  }
  setInterval(refresh, 2000);
})();
