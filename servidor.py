"""Servidor local para probar el juego en http://localhost:8123

Igual que `python -m http.server 8123`, pero le dice al navegador que NO guarde
copias de los archivos (así cada cambio se ve al recargar, en cualquier navegador).

Uso (desde la carpeta del juego):
    python servidor.py
"""

import http.server
import os
import socketserver

PUERTO = 8123


class SinCache(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0')
        self.send_header('Pragma', 'no-cache')
        self.send_header('Expires', '0')
        super().end_headers()


if __name__ == '__main__':
    os.chdir(os.path.dirname(os.path.abspath(__file__)))
    socketserver.TCPServer.allow_reuse_address = True
    with socketserver.ThreadingTCPServer(('', PUERTO), SinCache) as httpd:
        print(f'Juego en http://localhost:{PUERTO}  (Ctrl+C para cerrar)')
        httpd.serve_forever()
