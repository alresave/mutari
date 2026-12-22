# Pendientes

## Migración Angular

- [x] Configurar la compilación y los componentes de acceso, cuestionario, matches, dashboard y administración.
- [x] Preparar la demo interactiva con simulación y contrastar sus cálculos con el motor de equipos.
- [x] Verificar localmente registro, confirmación de correo, invitación, cuestionario completo, coincidencias y equipos con usuarios de prueba.
- [ ] Publicar las correcciones detectadas en la prueba local y verificar el recorrido con una cuenta real en producción.

## 1. Habilitar y comprobar Supabase Auth

- [ ] Confirmar en Supabase Dashboard que el proveedor **Email** está habilitado.
- [x] Confirmar que `alresave@gmail.com` existe, tiene correo confirmado, ha iniciado sesión y tiene rol administrador.
- [ ] Probar el flujo de `/app`: registro, confirmación de correo, inicio de sesión y cierre de sesión.
- [ ] Probar que un usuario sin sesión no puede consultar las rutas protegidas de `mcp`, `teams` y `admin`.

## 2. Completar la interfaz dating

- [x] Configurar `web/dating/supabase-config.js` con la URL del proyecto y su clave publishable/anon.
- [ ] Verificar registro, inicio de sesión y carga de matches en `/dating`.

## 3. Preparar invitaciones y administración

- [ ] Crear una empresa y un equipo con la cuenta administradora.
- [x] Preparar datos ficticios de demostración con miembros y candidatos de la misma empresa y cuestionarios completos.
- [x] Comprobar el visor público de la demo con los datos ficticios desplegados.
- [ ] Comprobar el visor de equipos privados con una sesión autorizada y resultados de compatibilidad.
- [ ] Crear, enviar y aceptar una invitación de empresa.
- [ ] Confirmar que el usuario invitado completa el cuestionario y aparece como candidato.

## 4. Antes de producción

- [ ] Contratar o configurar un proveedor SMTP y un dominio/remitente verificado.
- [ ] Configurar SMTP en Supabase Auth y probar correos de confirmación e invitación.
- [ ] Revisar `Site URL` y Redirect URLs de Supabase para los dominios finales y entornos permitidos.
- [ ] Revisar políticas de contraseñas, límites de registro y protección contra abuso de Auth.
- [ ] Pasar una prueba manual completa en Vercel antes de publicar.

## Estado actual

- Migraciones remotas: aplicadas.
- Demo pública desplegada (22-12-2026): 8 bloques, 64 preguntas, 5 empresas ficticias, 7 equipos, 35 miembros y 50 perfiles MCP completos. La demo pública usa exclusivamente datos ficticios.
- La cuenta `alresave@gmail.com` tiene rol administrador y correo confirmado; ha iniciado sesión anteriormente, pero no está asociada a ninguna empresa y no tiene acceso a equipos hasta que se le asigne una.
- Edge Functions (`mcp`, `teams`, `admin`): activas.
- CI y preview de Vercel: correctos.
- SMTP de producción: pendiente de credenciales.
