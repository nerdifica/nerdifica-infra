# Headers sent to the upstream apps. X-Forwarded-For/Host are overwritten
# (not appended) so a client can't spoof its IP or host to the app.
proxy_set_header Host $host;
proxy_set_header X-Real-IP $remote_addr;
proxy_set_header X-Forwarded-For $remote_addr;
proxy_set_header X-Forwarded-Host $host;
proxy_set_header X-Forwarded-Proto $scheme;
