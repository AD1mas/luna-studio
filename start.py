"""Start the built web app locally using only the Python standard library."""
from functools import partial
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from pathlib import Path
import webbrowser

handler = partial(SimpleHTTPRequestHandler, directory=str(Path(__file__).resolve().parent / "build" / "web"))
with ThreadingHTTPServer(("127.0.0.1", 8527), handler) as server:
    url = "http://127.0.0.1:8527/"
    print("Luna", url, " Ctrl+C to stop")
    webbrowser.open(url)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
