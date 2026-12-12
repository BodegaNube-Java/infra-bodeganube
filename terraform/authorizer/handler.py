"""Lambda authorizer del API Gateway (HTTP API, respuesta simple).

Valida el token preguntandole a ms-auth (GET /api/v1/auth/me) y revisa
que el rol del usuario pueda usar la ruta pedida. Asi la clave del JWT
vive solo en ms-auth.
"""
import json
import os
import urllib.error
import urllib.request

MS_AUTH_URL = os.environ["MS_AUTH_URL"]
# Ejemplo: {"GET /api/v1/catalogo": ["COMERCIO", "OPERARIO"]}
ROLES_POR_RUTA = json.loads(os.environ["ROLES_POR_RUTA"])


def handler(event, context):
    ruta = event.get("routeKey", "")
    token = (event.get("headers") or {}).get("authorization", "")
    roles = ROLES_POR_RUTA.get(ruta, [])

    if not token.startswith("Bearer ") or not roles:
        return {"isAuthorized": False}

    peticion = urllib.request.Request(
        MS_AUTH_URL + "/api/v1/auth/me", headers={"Authorization": token})
    try:
        with urllib.request.urlopen(peticion, timeout=5) as respuesta:
            usuario = json.load(respuesta)
    except (urllib.error.URLError, ValueError):
        # Token invalido (ms-auth responde 401) o ms-auth caido: se deniega
        print(f"{ruta} token rechazado por ms-auth")
        return {"isAuthorized": False}

    rol = usuario.get("rol")
    permitido = rol in roles
    print(f"{ruta} rol={rol} permitido={permitido}")
    return {
        "isAuthorized": permitido,
        "context": {"usuarioId": str(usuario.get("id")), "rol": str(rol)},
    }
