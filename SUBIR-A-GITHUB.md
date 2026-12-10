# Compilar en la nube (sin Xcode local)

1. En github.com crea un repositorio privado nuevo (p. ej. mp211-ios), vacío.
2. Sube el contenido de esta carpeta (incluida la carpeta oculta .github) al repositorio.
   En la web: "uploading an existing file" y arrastra todo; o con git desde Terminal:
   git init && git add -A && git commit -m "mp211 ios" && git branch -M main
   git remote add origin <URL> && git push -u origin main
3. Pestaña Actions > "iOS build". Al terminar (unos 5 min) abre la ejecución y descarga el artefacto "MP211Print-ipa".
   Si falla, descarga "build-log" y mándamelo (o copia las líneas con "error:").
4. Instala el .ipa en el iPhone con Sideloadly (sideloadly.io) usando tu Apple ID: conecta el iPhone por cable, arrastra el .ipa, Start.
5. En el iPhone: Ajustes > General > VPN y administración de dispositivos > confía en tu Apple ID.
   (Con Apple ID gratuito la app caduca a los 7 días; se reinstala igual.)
