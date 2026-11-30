# DATATEK en pausa (30 nov 2026)

Se pausó para terminar DtekPro. Flota (107–108) y Huella (209–211) quedaron mezclados en la rama y probados.
Fuego, Colonia y Obra quedaron a medias: su trabajo está en estos paquetes git, sin mezclar y sin probar completo
(el último commit de cada uno dice «A medias»).

Para retomar uno (ejemplo Fuego):

    git fetch pausa/fuego.bundle "$(git bundle list-heads pausa/fuego.bundle | cut -d" " -f2):retomar-fuego"
    git log --oneline 2230309..retomar-fuego

Cada paquete parte de 2230309. Revisar, terminar, correr `npm test` y `npm run pantallas:<producto>`, y mezclar.

Pendiente de correr en Supabase: Flota 107–108, Huella 208–211, Fuego 310 (`npm run supabase:pendientes`).
