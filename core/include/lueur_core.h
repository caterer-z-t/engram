#pragma once

typedef struct Lueur Lueur;

/// Create an engine. Free it with lueur_free.
Lueur *lueur_new(const char *language);
void lueur_free(Lueur *engine);

/// Run an operation. Takes and returns JSON. The result is {"ok": ...} or
/// {"error": "message", "kind": "NetworkError"}. Free it with lueur_string_free.
/// Safe to call from any thread; may block on disk or the network.
char *lueur_call(const Lueur *engine, const char *op, const char *json);
void lueur_string_free(char *s);
