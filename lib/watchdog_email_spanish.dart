// watchdog_email_spanish.dart - the watchdog's emails in Spanish (ID-1051).
//
// This program is free software: you can redistribute it and/or modify it under the terms
// of the GNU General Public License as published by the Free Software Foundation, either
// version 3 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
// without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
// See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with this program.
// If not, see https://www.gnu.org/licenses/.
//
// Copyright (C) 2026 Andrew Newbury.
//
// The English script is left exactly as it is. A Spanish one is the same script with the email's words swapped: each pair below is
// a piece of the built text, English and Spanish, and nothing else changes, so the checks, the rebuild and the router's log are
// the English script's own. `watchdog_email_spanish_test.dart` fails on a pair the script no longer holds.
//
// An accented letter is written here as `~225~` (its code point between tildes): the script stays ASCII and the text passes
// through the HTML escaping untouched. The script turns each back just before it sends, into an entity in the HTML email and into
// the UTF-8 bytes in the plain fault email.

import 'dart:convert' show utf8;

/// The subject's word for each status. Plain ASCII, so the subject needs no encoding.
const Map<String, String> kSpanishSubjectWords = {
  'SUCCESS': 'CORRECTO',
  'FAILED': 'FALLO',
  'RECOVERED': 'RECUPERADO',
  'TEST email': 'Correo de PRUEBA',
  'ERROR': 'ERROR',
};

/// The default subject, and its Spanish. The user's own words are never changed.
const String kEnglishDefaultSubject = 'cfg-pia-wg alert';
const String kSpanishDefaultSubject = 'Alerta de cfg-pia-wg';

/// The accented characters the Spanish text uses.
const String kSpanishAccented = 'áéíóúñÁÉÍÓÚÑ¿¡';

/// [text] with every marker made the entity it stands for, as the router does to the HTML email.
String emailAccentEntities(String text) => text.replaceAllMapped(RegExp(r'~(\d+)~'), (m) => '&#${m.group(1)};');

/// Turns each marker in the HTML message into its entity.
const String kEntitySedCommand = r'''sed -i 's/~\([0-9][0-9]*\)~/\&#\1;/g' "$TMPMAIL"''';

/// Turns each marker in the plain fault message into its UTF-8 bytes, written as printf escapes so the script stays ASCII.
String get kUtf8SedCommand {
  final swaps = kSpanishAccented.runes.map((r) {
    final bytes = utf8.encode(String.fromCharCode(r)).map((b) => '\\${b.toRadixString(8)}').join();
    return 's/~$r~/\$(printf \'$bytes\')/g';
  });
  return 'sed -i "${swaps.join(';')}" "\$TMPMAIL"';
}

/// Text of the built email page, as both the script and the test email hold it.
const List<(String, String)> kSpanishPagePairs = [
  ('lang="en"', 'lang="es"'),
  ('>LIKELY CAUSE</b>', '>CAUSA PROBABLE</b>'),
  ('>successful reconfigures</div>', '>reconfiguraciones correctas</div>'),
  ('>failed reconfigures</div>', '>reconfiguraciones fallidas</div>'),
  ('>Recorded by this router since ', '>Registrado por este router desde '),
  ('>REVIEW ON PLAY STORE</a>', '>RESE~209~A EN PLAY STORE</a>'),
  ('>REVIEW ON APP STORE</a>', '>RESE~209~A EN APP STORE</a>'),
  ('>DONATE WITH PAYPAL</a>', '>DONAR CON PAYPAL</a>'),
  ('>SUPPORT ON PATREON</a>', '>APOYAR EN PATREON</a>'),
  ('>Report</a> a problem with <span', '>Informa de</a> un problema con <span'),
  (' by <a', ' por <a'),
  ('>WHAT TO DO</div>', '>QU~201~ HACER</div>'),
  ('>HISTORY</div>', '>HISTORIAL</div>'),
  ('>ROUTER LOG (last 10 lines)</div>', '>REGISTRO DEL ROUTER (~250~ltimas 10 l~237~neas)</div>'),
  ('Check your PIA username and password in the app: open ', 'Revisa tu usuario y contrase~241~a de PIA en la app: abre '),
  ('For the full history, open ', 'Para ver el historial completo, abre '),
  // The longer of the two first: the shorter is its tail.
  (' in the app, select the slot, then ', ' en la app, elige la ranura y despu~233~s '),
  (', select the slot, then ', ', elige la ranura y despu~233~s '),
  (
    'PIA rate-limits repeated token requests; if the code above is 403, wait 30 minutes before intervening.',
    'PIA limita las peticiones de acceso repetidas; si el c~243~digo de arriba es 403, espera 30 minutos antes de intervenir.',
  ),
  ('Review your router log.', 'Revisa el registro de tu router.'),
  ('Is your PIA user account active?', '~191~Est~225~ activa tu cuenta de PIA?'),
  (
    'Reviews are how other people find cfg-pia-wg. If it&#39;s kept your VPN up, ',
    'Las rese~241~as son la forma de que otras personas encuentren cfg-pia-wg. Si ha mantenido tu VPN en pie, ',
  ),
  ('a quick 30-second review', 'una rese~241~a r~225~pida de 30 segundos'),
  (' really helps both the community and me. I read every review.', ' ayuda de verdad a la comunidad y a m~237~. Leo todas las rese~241~as.'),
  (
    'Please make a donation to keep this app free and available to the community.',
    'Haz un donativo para que esta app siga siendo gratuita y est~233~ disponible para la comunidad.',
  ),
  ('Thank you,<br>', 'Gracias,<br>'),
  ('You are receiving this email because alerts are enabled for ', 'Recibes este correo porque los avisos est~225~n activados para '),
  (' on this router. To turn them off, open ', ' en este router. Para desactivarlos, abre '),
  (', then deselect ', ' y desmarca '),
  ('Enable email alerts', 'Activar avisos por correo'),
  // The app's own names for its screens and buttons.
  ('>WATCHDOG</span>', '>VIGILANTE</span>'),
  ('>CREATE/EDIT</span>', '>CREAR/EDITAR</span>'),
  ('>VIEW ROUTER WATCHDOG LOG</span>', '>VER REGISTRO DEL VIGILANTE</span>'),
];

/// The status banner's headings, held in shell variables in the script.
const List<(String, String)> kSpanishHeadlinePairs = [
  ('SUCCESS &#183; TUNNEL REBUILT', 'CORRECTO &#183; T~218~NEL RECONSTRUIDO'),
  ('RECOVERED &#183; NO REBUILD NEEDED', 'RECUPERADO &#183; SIN NECESIDAD DE RECONSTRUIR'),
  ('FAILED &#183; TUNNEL NOT REBUILT', 'FALLO &#183; T~218~NEL NO RECONSTRUIDO'),
  ('SUCCESS &#183; WATCHDOG DEPLOYED', 'CORRECTO &#183; VIGILANTE INSTALADO'),
  ('FAILED &#183; TUNNEL NOT BROUGHT UP', 'FALLO &#183; NO SE PUDO LEVANTAR EL T~218~NEL'),
];

/// The banner heading only the test email carries.
const (String, String) kSpanishTestHeadline = ('TEST EMAIL', 'CORREO DE PRUEBA');

/// The test email's own words, which the app writes and the script never does.
const List<(String, String)> kSpanishTestPairs = [
  (
    'This is a test email from cfg-pia-wg. Your SMTP settings work; watchdog alerts will reach this address.',
    'Este es un correo de prueba de cfg-pia-wg. Tus ajustes SMTP funcionan; los avisos del vigilante llegar&#225;n a esta direcci&#243;n.',
  ),
  ('>WHAT HAPPENED</div>', '>QU~201~ PAS~211~</div>'),
  ('>Event</td>', '>Suceso</td>'),
  ('>test email sent by hand from the watchdog configuration screen</td>', '>correo de prueba enviado a mano desde la configuraci~243~n del vigilante</td>'),
  ('>Interval</td>', '>Intervalo</td>'),
  ('>not set, watchdog has yet to be saved and deployed</td>', '>sin elegir, falta guardar e instalar el vigilante</td>'),
  (' minutes</td>', ' minutos</td>'),
  ('>Name</td>', '>Nombre</td>'),
  ('>Model</td>', '>Modelo</td>'),
  ('>Time</td>', '>Hora</td>'),
  ('>Uptime</td>', '>Encendido</td>'),
  ('>Watchdog</td>', '>Vigilante</td>'),
  ('region not yet set, configuration pending deployment', 'regi~243~n sin elegir, falta instalar la configuraci~243~n'),
  (', sent by cfg-pia-wg ', ', enviado por cfg-pia-wg '),
];

/// The email sent when a script itself is at fault. It is plain text.
const List<(String, String)> kSpanishFaultPairs = [
  (
    'echo "This watchdog could not do its job as it should, so it may not be looking after this tunnel."',
    'echo "Este vigilante no pudo hacer su trabajo como debe, as~237~ que puede que no est~233~ cuidando este t~250~nel."',
  ),
  ('echo "WHAT HAPPENED"', 'echo "QU~201~ PAS~211~"'),
  ('echo "Event: \$1"', 'echo "Suceso: \$(ev_es "\$1")"'),
  ('echo "Time: \$(date', 'echo "Hora: \$(date'),
  (
    'echo "Watchdog: \$IFACE:\$DESC\${APPVER:+, deployed by cfg-pia-wg \$APPVER}"',
    'echo "Vigilante: \$IFACE:\$DESC\${APPVER:+, instalado por cfg-pia-wg \$APPVER}"',
  ),
  ('echo "WHAT TO DO"', 'echo "QU~201~ HACER"'),
  (
    'echo "Content-Type: text/plain; charset=utf-8"',
    'echo "Content-Type: text/plain; charset=utf-8"\n    echo "Content-Transfer-Encoding: 8bit"',
  ),
  (
    'echo "Open cfg-pia-wg and connect to this router: it replaces a damaged or out-of-date script by itself, or use UPDATE WATCHDOG VERSION in ABOUT. ROUTER LOG in the app shows this error in red."',
    'echo "Abre cfg-pia-wg y con~233~ctate a este router: sustituye por s~237~ sola un script da~241~ado o antiguo, o usa ACTUALIZAR VERSI~211~N DEL VIGILANTE en ACERCA DE. REGISTRO DEL ROUTER en la app muestra este error en rojo."',
  ),
  (
    'echo "Further emails about this wait longer each time while it lasts."\n  } >> "\$TMPMAIL"',
    'echo "Mientras dure, los siguientes correos sobre esto se espaciar~225~n cada vez m~225~s."\n  } >> "\$TMPMAIL"\n  __UTF8_SED__',
  ),
];

/// Text the script builds as it runs.
const List<(String, String)> kSpanishScriptPairs = [
  // Headings and row names.
  ('h_sec_open "WHAT HAPPENED"', 'h_sec_open "QU~201~ PAS~211~"'),
  ('h_sec_open "CHECKS AFTER THE REBUILD"', 'h_sec_open "COMPROBACIONES TRAS RECONSTRUIR"'),
  ('h_sec_open "TIMELINE"', 'h_sec_open "CRONOLOG~205~A"'),
  ('lrow "Event" "\$DETAIL"', 'lrow "Suceso" "\$(ev_es "\$DETAIL")"'),
  ('lrow "Failed check" "\$FIRSTWHY"', 'lrow "Fallo detectado" "\$(ev_es "\$FIRSTWHY")"'),
  ('lrow "Kill switch"', 'lrow "Corte de seguridad"'),
  ('lrow "Attempt"', 'lrow "Intento"'),
  ('lrow "Next attempt"', 'lrow "Pr~243~ximo intento"'),
  ('lrow "Interval"', 'lrow "Intervalo"'),
  ('lrow "Name"', 'lrow "Nombre"'),
  ('lrow "Model"', 'lrow "Modelo"'),
  ('lrow "Time"', 'lrow "Hora"'),
  ('lrow "Uptime"', 'lrow "Encendido"'),
  ('lrow "Watchdog"', 'lrow "Vigilante"'),
  ('h_note "Default connection."', 'h_note "Conexi~243~n predeterminada."'),
  ('h_note "Server list."', 'h_note "Lista de servidores."'),
  (
    "PIA's server list failed its signature check on this run, so it was not used: a list that fails PIA's signature check might have been tampered with. The server was chosen from the last list that passed, verified on \$SLFALLBACK. PIA servers added or moved since then are not seen until a new list passes.",
    'La lista de servidores de PIA no super~243~ la comprobaci~243~n de firma en esta ejecuci~243~n, as~237~ que no se us~243~: una lista que falla esa comprobaci~243~n podr~237~a haber sido manipulada. El servidor se eligi~243~ de la ~250~ltima lista que la super~243~, verificada el \$(ev_es "\$SLFALLBACK"). Los servidores de PIA a~241~adidos o movidos desde entonces no se ven hasta que pase una lista nueva.',
  ),

  // The banner's sentence.
  ('OPENING="Watchdog deployed and the tunnel is up."', 'OPENING="Vigilante instalado y el t~250~nel est~225~ en marcha."'),
  ('OPENING="Watchdog deployed but the tunnel could NOT be brought up."', 'OPENING="Vigilante instalado, pero NO se pudo levantar el t~250~nel."'),
  (
    'OPENING="Connectivity was lost and the tunnel is working again without a rebuild."',
    'OPENING="Se perdi~243~ la conexi~243~n y el t~250~nel vuelve a funcionar sin reconstruirlo."',
  ),
  ('OPENING="Connectivity was lost and the tunnel has been rebuilt."', 'OPENING="Se perdi~243~ la conexi~243~n y el t~250~nel se ha reconstruido."'),
  (
    'OPENING="Connectivity was lost and the tunnel could NOT be rebuilt."',
    'OPENING="Se perdi~243~ la conexi~243~n y NO se pudo reconstruir el t~250~nel."',
  ),

  // The inbox line.
  ('echo "Watchdog deployed; the tunnel is up on ', 'echo "Vigilante instalado; el t~250~nel est~225~ en marcha en '),
  (
    'echo "Down \${DOWNDUR:-for an unknown time}, rebuilt on \${SRVNAME:-\$SRVADDR}. Nothing for you to do."',
    'echo "Ca~237~do \${DOWNDUR:-un tiempo desconocido}, reconstruido en \${SRVNAME:-\$SRVADDR}. No tienes que hacer nada."',
  ),
  (
    'echo "Back without a rebuild after \${DOWNDUR:-an unknown time}. Nothing for you to do."',
    'echo "De vuelta sin reconstruir tras \${DOWNDUR:-un tiempo desconocido}. No tienes que hacer nada."',
  ),
  ('echo "Watchdog deployed, but the tunnel could not be brought up."', 'echo "Vigilante instalado, pero no se pudo levantar el t~250~nel."'),
  (
    'echo "The tunnel could not be rebuilt\${NEXTAT:+; next attempt at approximately \$NEXTAT}."',
    'echo "No se pudo reconstruir el t~250~nel\${NEXTAT:+; pr~243~ximo intento hacia las \$NEXTAT}."',
  ),

  // The tiles.
  ('addli "last seen good \$LASTGOODT"', 'addli "visto bien por ~250~ltima vez el \$LASTGOODT"'),
  ('addli "tunnel was up for \$UPFOR"', 'addli "el t~250~nel llevaba en marcha \$UPFOR"'),
  ('addli "no successful check since the router last rebooted"', 'addli "ninguna comprobaci~243~n correcta desde el ~250~ltimo reinicio del router"'),
  ('h_tile "\$1" "unknown"', 'h_tile "\$1" "desconocido"'),
  ('addli "\$SRVRTT ms ping to the server"', 'addli "\$SRVRTT ms de ping al servidor"'),
  ('addli "handshake \${AGE}s ago"', 'addli "handshake hace \${AGE}s"'),
  ('addli "was \$PREVSERVER"', 'addli "antes \$PREVSERVER"'),
  ('addli "traffic now exits from ', 'addli "el tr~225~fico sale ahora por '),
  ('tile_server "Connected to"', 'tile_server "Conectado a"'),
  ('tile_server "Reconnected to"', 'tile_server "Reconectado a"'),
  ('tile_down "Tunnel was down for"', 'tile_down "El t~250~nel estuvo ca~237~do"'),
  ('tile_down "Tunnel has been down for"', 'tile_down "El t~250~nel lleva ca~237~do"'),
  ('addli "it recovered before the next one"', 'addli "se recuper~243~ antes del siguiente"'),
  ('h_tile "Failed rebuilds"', 'h_tile "Reconstrucciones fallidas"'),
  ('addli "since the last success"', 'addli "desde el ~250~ltimo ~233~xito"'),
  ('h_tile "Attempt"', 'h_tile "Intento"'),

  // The checks.
  ('"Handshake with \${SRVNAME:-the server} completed"', '"Handshake con \${SRVNAME:-el servidor} completado"'),
  ('"Name lookups are answered through the tunnel"', '"Las consultas de nombres se responden a trav~233~s del t~250~nel"'),
  ('"Name lookups: \$DNS1 does not answer through the tunnel"', '"Consultas de nombres: \$DNS1 no responde a trav~233~s del t~250~nel"'),
  ('"A request through the tunnel reached PIA and came back from \$EXITIP"', '"Una petici~243~n por el t~250~nel lleg~243~ a PIA y volvi~243~ desde \$EXITIP"'),
  ('"A request through the tunnel to PIA got no answer"', '"Una petici~243~n a PIA por el t~250~nel no obtuvo respuesta"'),

  // The timeline.
  ('"Last seen good" "\$C_OK"', '"Visto bien por ~250~ltima vez" "\$C_OK"'),
  ('"First check failed: \$FIRSTWHY"', '"Primera comprobaci~243~n fallida: \$(ev_es "\$FIRSTWHY")"'),
  (
    '"The router had no internet on its WAN: \$WANC check(s) found it down, the last at \$(clk "\$WANL")"',
    '"El router no ten~237~a internet en su WAN: \$WANC comprobaciones la encontraron ca~237~da, la ~250~ltima a las \$(clk "\$WANL")"',
  ),
  ('ATTWORD="Name resolution lost"', 'ATTWORD="Se perdi~243~ la resoluci~243~n de nombres"'),
  ('ATTWORD="Connectivity lost"', 'ATTWORD="Se perdi~243~ la conexi~243~n"'),
  ('"\$ATTWORD; reconfiguring (attempt #\${CNT:-1})"', '"\$ATTWORD; reconfigurando (intento #\${CNT:-1})"'),
  (
    '"VPN is now active and operating again on \${SRVNAME:-\$SRVADDR}.\${DOWNDUR:+ This VPN was down for \$DOWNDUR}"',
    '"La VPN vuelve a estar activa y funcionando en \${SRVNAME:-\$SRVADDR}.\${DOWNDUR:+ Esta VPN estuvo ca~237~da \$DOWNDUR}"',
  ),
  (
    '"The tunnel passed its check again without a rebuild.\${DOWNDUR:+ This VPN was down for \$DOWNDUR}"',
    '"El t~250~nel volvi~243~ a superar la comprobaci~243~n sin reconstruirlo.\${DOWNDUR:+ Esta VPN estuvo ca~237~da \$DOWNDUR}"',
  ),
  ('"Attempt #\${CNT:-1} failed: \$DETAIL"', '"Fall~243~ el intento #\${CNT:-1}: \$(ev_es "\$DETAIL")"'),
  ('"Next attempt at approximately \$NEXTAT, in \$NEXTIN minutes"', '"Pr~243~ximo intento hacia las \$NEXTAT, en \$NEXTIN minutos"'),

  // Rows built during the run.
  ('ATTEMPTV="\${CNT:-1} since the last success"', 'ATTEMPTV="\${CNT:-1} desde el ~250~ltimo ~233~xito"'),
  ('NEXTV="approximately \$NEXTAT, in \$NEXTIN minutes"', 'NEXTV="hacia las \$NEXTAT, en \$NEXTIN minutos"'),
  ('HSDESC=" (handshake \${AGE}s ago)"', 'HSDESC=" (handshake hace \${AGE}s)"'),
  ('INTERVALV="\$INTERVAL minutes"', 'INTERVALV="\$INTERVAL minutos"'),
  (
    'ATTEMPTV="\$PRIORFAILS failed since the last success; it recovered before the next one"',
    'ATTEMPTV="\$PRIORFAILS fallidos desde el ~250~ltimo ~233~xito; se recuper~243~ antes del siguiente"',
  ),
  ('WDROW="\$WDROW, deployed by cfg-pia-wg \$APPVER"', 'WDROW="\$WDROW, instalado por cfg-pia-wg \$APPVER"'),
  (
    '"\$MISSED earlier alert(s) could not be sent, the most recent at \${MISSEDAT:-an unknown time} - the router could not reach the mail server."',
    '"No se pudieron enviar \$MISSED avisos anteriores, el m~225~s reciente el \${MISSEDAT:-un momento desconocido}: el router no lleg~243~ al servidor de correo."',
  ),

  // The causes.
  (
    "echo \"PIA's login service isn't answering. This is at PIA's end and usually fixes itself. The watchdog retries automatically, you don't need to do anything.\"",
    'echo "El servicio de acceso de PIA no responde. Es cosa de PIA y suele arreglarse solo. El vigilante reintenta autom~225~ticamente, no tienes que hacer nada."',
  ),
  (
    'echo "PIA turned the login down: the username and password stored on this router may be wrong, or PIA may be limiting repeated requests. See WHAT TO DO below."',
    'echo "PIA rechaz~243~ el acceso: el usuario y la contrase~241~a guardados en este router pueden estar mal, o PIA puede estar limitando peticiones repetidas. Mira QU~201~ HACER m~225~s abajo."',
  ),
];

/// The kill switch line and the default connection's note, which differ by firmware: each build holds some of these.
const List<(String, String)> kSpanishFirmwarePairs = [
  // Stock.
  (
    'KILLSW_UP="none on this firmware, and no devices are pinned to this tunnel"',
    'KILLSW_UP="no hay en este firmware, y ning~250~n dispositivo est~225~ asignado a este t~250~nel"',
  ),
  (
    'KILLSW_UP="if this tunnel breaks, \$NAMES will have no internet until it is rebuilt by the watchdog"',
    'KILLSW_UP="si este t~250~nel falla, sin internet hasta que el vigilante lo reconstruya: \$NAMES"',
  ),
  (
    'KILLSW_FIXED="the app\'s guard kept \$NAMES pinned to this tunnel, and off the internet while this tunnel was down"',
    'KILLSW_FIXED="la protecci~243~n de la app mantuvo en este t~250~nel, y sin internet mientras el t~250~nel estuvo ca~237~do, a: \$NAMES"',
  ),
  (
    'KILLSW_DOWN="the app\'s guard is keeping \$NAMES pinned to this tunnel, and off the internet until it is back"',
    'KILLSW_DOWN="la protecci~243~n de la app mantiene en este t~250~nel, y sin internet hasta que vuelva, a: \$NAMES"',
  ),
  (
    'KILLSW_UP="not fully in place - the app\'s guard covers \$GUARDED of the \$PINNED \$DEVS pinned to this tunnel (\$NAMES). While this tunnel is up and not answering, all of them have no internet; if it is switched off, the others use the internet without the VPN. Opening DEVICES in the app and applying any change puts it back"',
    'KILLSW_UP="incompleto: la protecci~243~n de la app cubre \$GUARDED de \$PINNED \$DEVS a este t~250~nel (\$NAMES). Mientras el t~250~nel est~233~ en marcha y sin responder, ninguno tiene internet; si se desactiva, los dem~225~s usan internet sin la VPN. Abrir DISPOSITIVOS en la app y aplicar cualquier cambio la repone"',
  ),
  ('DEVS="devices"', 'DEVS="dispositivos asignados"'),
  ('DEVS="device"', 'DEVS="dispositivo asignado"'),
  (
    'DEFUSE="This tunnel is the router\'s default connection, used by every device not pinned to another tunnel."',
    'DEFUSE="Este t~250~nel es la conexi~243~n predeterminada del router, la que usan todos los dispositivos no asignados a otro t~250~nel."',
  ),
  (
    'DEFNOTE_UP="\$DEFUSE If it stops answering, they have no internet until the watchdog rebuilds it. If it\'s switched off, they use your internet connection directly, without the VPN."',
    'DEFNOTE_UP="\$DEFUSE Si deja de responder, no tienen internet hasta que el vigilante lo reconstruya. Si se desactiva, usan tu conexi~243~n a internet directamente, sin la VPN."',
  ),
  (
    'DEFNOTE_FIXED="\$DEFUSE While it was down, those devices had no internet, name lookups included, until it was working again."',
    'DEFNOTE_FIXED="\$DEFUSE Mientras estuvo ca~237~do, esos dispositivos no tuvieron internet, ni consultas de nombres, hasta que volvi~243~ a funcionar."',
  ),
  (
    'DEFNOTE_DOWN="\$DEFUSE While it isn\'t answering, those devices have no internet, name lookups included."',
    'DEFNOTE_DOWN="\$DEFUSE Mientras no responda, esos dispositivos no tienen internet, ni consultas de nombres."',
  ),
  // Merlin.
  (
    'KILLSW_UP="ON in the router\'s settings, so Merlin blocks the devices it routes through this tunnel if the tunnel drops"',
    'KILLSW_UP="ACTIVADO en los ajustes del router, as~237~ que Merlin bloquea los dispositivos que env~237~a por este t~250~nel si el t~250~nel cae"',
  ),
  (
    'KILLSW_FIXED="ON in the router\'s settings; what Merlin blocked while the tunnel was down was not checked"',
    'KILLSW_FIXED="ACTIVADO en los ajustes del router; no se comprob~243~ qu~233~ bloque~243~ Merlin mientras el t~250~nel estuvo ca~237~do"',
  ),
  (
    'KILLSW_DOWN="ON in the router\'s settings, so Merlin should be blocking the devices it routes through this tunnel"',
    'KILLSW_DOWN="ACTIVADO en los ajustes del router, as~237~ que Merlin deber~237~a estar bloqueando los dispositivos que env~237~a por este t~250~nel"',
  ),
  ('KILLSW_UP="OFF - the kill switch is available but is not enabled"', 'KILLSW_UP="DESACTIVADO: el corte de seguridad existe pero no est~225~ activado"'),
  (
    'The app\'s guard also holds \$NAMES to this tunnel: no internet if it breaks or is switched off, until it is back"',
    'La protecci~243~n de la app tambi~233~n sujeta \$NAMES a este t~250~nel: sin internet si falla o se desactiva, hasta que vuelva"',
  ),
  (
    'The app\'s guard kept \$NAMES pinned to this tunnel, and off the internet while it was down"',
    'La protecci~243~n de la app mantuvo en este t~250~nel, y sin internet mientras estuvo ca~237~do, a: \$NAMES"',
  ),
  (
    'The app\'s guard is keeping \$NAMES pinned to this tunnel, and off the internet until it is back"',
    'La protecci~243~n de la app mantiene en este t~250~nel, y sin internet hasta que vuelva, a: \$NAMES"',
  ),
  (
    'GNOTE="The app\'s guard is not fully in place: it covers \$GUARDED of the \$PINNED \$DEVS pinned to this tunnel (\$NAMES), so the others can reach the internet another way while it is switched off. Opening DEVICES in the app and applying any change puts it back"',
    'GNOTE="La protecci~243~n de la app est~225~ incompleta: cubre \$GUARDED de \$PINNED \$DEVS a este t~250~nel (\$NAMES), as~237~ que los dem~225~s pueden salir a internet por otro camino mientras est~233~ desactivado. Abrir DISPOSITIVOS en la app y aplicar cualquier cambio la repone"',
  ),
];

/// The words of a failure as the script logs it, and as a Spanish email says them. The log itself stays English; `ev_es` swaps
/// these in the copy the email shows.
const List<(String, String)> kSpanishEventPhrases = [
  // What the run did.
  ('watchdog deployed', 'vigilante instalado'),
  ('reconfigured successfully on attempt ', 'reconfigurado correctamente en el intento '),
  (', after its DNS server stopped answering; it answers again', ', despu~233~s de que su servidor DNS dejara de responder; ya responde'),
  ('rebuilt on attempt ', 'reconstruido en el intento '),
  (', but its DNS server ', ', pero su servidor DNS '),
  (
    ' still does not answer through it, so devices pinned to it cannot look names up',
    ' sigue sin responder por ~233~l, as~237~ que los dispositivos asignados no pueden consultar nombres',
  ),
  (
    ", and nor can any device not pinned to another tunnel, as this is the router's default connection",
    ', ni tampoco los dispositivos no asignados a otro t~250~nel, porque es la conexi~243~n predeterminada del router',
  ),
  (
    ' after its DNS server stopped answering; whether it answers now could not be checked',
    ' despu~233~s de que su servidor DNS dejara de responder; no se pudo comprobar si responde ahora',
  ),

  // The first failed check.
  ('the check failed', 'la comprobaci~243~n fall~243~'),
  ('the interface ', 'la interfaz '),
  (' is down or absent', ' est~225~ ca~237~da o no existe'),
  ('no handshake, and both pings failed', 'sin handshake, y los dos ping fallaron'),
  ('the tunnel is up and handshaking, but its DNS server ', 'el t~250~nel est~225~ en marcha y hace handshake, pero su servidor DNS '),
  (' has answered nothing twice in a row', ' no ha respondido dos veces seguidas'),

  // A tunnel that came back by itself.
  (' passed its check again with no rebuild', ' volvi~243~ a superar la comprobaci~243~n sin reconstruirlo'),
  (' earlier attempts to rebuild it failed', ' intentos anteriores de reconstruirlo fallaron'),
  (' earlier attempt to rebuild it failed', ' intento anterior de reconstruirlo fall~243~'),

  ('an unknown date', 'una fecha desconocida'),

  // Why a rebuild stopped.
  ('desc is empty', 'desc est~225~ vac~237~o'),
  ('jq is not installed', 'jq no est~225~ instalado'),
  ('PIA username is not set', 'falta el usuario de PIA'),
  ("PIA's CA certificate could not be written to ", 'No se pudo escribir el certificado de PIA en '),
  (
    ", so the tunnel's key can't be registered safely. Check that the router has space left on /jffs.",
    ', as~237~ que la clave del t~250~nel no se puede registrar con seguridad. Comprueba que queda espacio en /jffs en el router.',
  ),
  (
    'failed to obtain PIA token: curl reported success but returned nothing at all (no status, no body, no error). Usually means the network was still coming back up.',
    'no se obtuvo el acceso de PIA: curl dijo que todo fue bien pero no devolvi~243~ nada. Suele significar que la red a~250~n se estaba recuperando.',
  ),
  ('PIA rejected the username and password stored on this router', 'PIA rechaz~243~ el usuario y la contrase~241~a guardados en este router'),
  (
    '. The PIA username is the one PIA issued for the VPN, not an email address and not the router login. Fix it in the app: WATCHDOG, CREATE/EDIT, SAVE & DEPLOY.',
    '. El usuario de PIA es el que PIA dio para la VPN, no un correo ni el usuario del router. Corr~237~gelo en la app: VIGILANTE, CREAR/EDITAR, GUARDAR E INSTALAR.',
  ),
  ("PIA's login service isn't answering", 'El servicio de acceso de PIA no responde'),
  ("This is at PIA's end; the watchdog will try again.", 'Es cosa de PIA; el vigilante lo intentar~225~ de nuevo.'),
  ("PIA's login service didn't answer within 15 s.", 'El servicio de acceso de PIA no respondi~243~ en 15 s.'),
  ("Couldn't reach PIA's login service", 'No se pudo llegar al servicio de acceso de PIA'),
  ("PIA's login service answered HTTP ", 'El servicio de acceso de PIA respondi~243~ HTTP '),
  ('with nothing, not a login token.', 'vac~237~o, sin permiso de acceso.'),
  (', not a login token.', ', sin permiso de acceso.'),
  ("Couldn't get a login token from PIA: ", 'PIA no dio permiso de acceso: '),
  ('The watchdog will try again.', 'El vigilante lo intentar~225~ de nuevo.'),
  ("Couldn't fetch PIA's server list", 'No se pudo descargar la lista de servidores de PIA'),
  ('This is a network problem, not a region problem.', 'Es un problema de red, no de la regi~243~n.'),
  (
    "PIA's server list failed its signature check, so it was not used: it might have been tampered with. This router has no earlier list that passed to fall back on, so the tunnel can't be rebuilt until a list passes. If this goes on, PIA may have changed how it signs the list: check for an app update, then SAVE & DEPLOY the watchdog again.",
    'La lista de servidores de PIA no super~243~ la comprobaci~243~n de firma, as~237~ que no se us~243~: podr~237~a haber sido manipulada. El router no tiene una lista anterior v~225~lida, as~237~ que el t~250~nel no se puede reconstruir hasta que pase una. Si sigue as~237~, puede que PIA haya cambiado la firma: busca una actualizaci~243~n de la app y despu~233~s pulsa GUARDAR E INSTALAR en el vigilante.',
  ),
  ('the PIA server list downloaded but could not be parsed', 'la lista de servidores de PIA se descarg~243~ pero no se pudo leer'),
  ('. Check ', '. Comprueba que '),
  (' runs on this router.', ' funciona en este router.'),
  ('PIA no longer lists the region ', 'PIA ya no incluye la regi~243~n '),
  (
    ' regions offered). Either the slot description does not match a PIA region id exactly, or PIA has taken that region out of service - regions have been seen to drop off the list and come back. Pick another region in the app if it does not return.',
    ' regiones ofrecidas). O la descripci~243~n de la ranura no coincide exactamente con una regi~243~n de PIA, o PIA la ha retirado: a veces desaparecen y vuelven. Si no vuelve, elige otra regi~243~n en la app.',
  ),
  ('none of the ', 'ninguno de los '),
  (' PIA servers for ', ' servidores de PIA de '),
  (
    ' answered a ping. The server list downloaded, so this is the router reaching PIA, not the region.',
    ' respondi~243~ al ping. La lista se descarg~243~, as~237~ que el problema es llegar desde el router, no la regi~243~n.',
  ),
  ("Couldn't register this tunnel's new key with the PIA server ", 'No se pudo registrar la clave nueva del t~250~nel en el servidor de PIA '),
  ('addKey failed (status: ', 'fall~243~ addKey (estado: '),
  ('incomplete addKey response', 'respuesta incompleta de addKey'),
  ('the router skipped the restart of ', 'el router omiti~243~ el reinicio de '),
  (
    ' twice, so the new server was never applied. The router may be busy; the next check tries again',
    ' dos veces, as~237~ que el servidor nuevo no se aplic~243~. El router puede estar ocupado; la pr~243~xima comprobaci~243~n lo intenta de nuevo',
  ),
  (' did not come up after reconfiguration (configured: ', ' no arranc~243~ tras reconfigurarlo (configuradas: '),
  (' came up but the PIA server never answered it (no handshake in 20s)', ' arranc~243~, pero el servidor de PIA no respondi~243~ (sin handshake en 20 s)'),

  // curl's failure in words.
  ("couldn't look up the address", 'no se encontr~243~ la direcci~243~n'),
  ("couldn't connect", 'no se pudo conectar'),
  ('the server refused the request', 'el servidor rechaz~243~ la petici~243~n'),
  ('no answer in time', 'no hubo respuesta a tiempo'),
  ("the secure connection failed: the server's certificate wasn't trusted", 'fall~243~ la conexi~243~n segura: el certificado del servidor no es de confianza'),
  ('the secure connection failed', 'fall~243~ la conexi~243~n segura'),
  ('the request failed (curl error ', 'fall~243~ la petici~243~n (error de curl '),

  // Whose end it was.
  ("This is usually at PIA's end; the watchdog will try again.", 'Suele ser cosa de PIA; el vigilante lo intentar~225~ de nuevo.'),
  ("The router couldn't look up ", 'El router no pudo consultar '),
  (": its own name lookups aren't answering", ': sus propias consultas de nombres no responden'),
  (', and they go through ', ', y pasan por '),
  (', the tunnel being rebuilt', ', el t~250~nel que se est~225~ reconstruyendo'),
  ("The request never reached PIA, so this is not at PIA's end.", 'La petici~243~n no lleg~243~ a PIA, as~237~ que no es cosa de PIA.'),

  // A script's own fault.
  (' is damaged (', ' est~225~ da~241~ado ('),
  (
    ' bytes, and its last line is missing), so this watchdog is not running.',
    ' bytes, y falta su ~250~ltima l~237~nea), as~237~ que este vigilante no est~225~ funcionando.',
  ),
  ('Open the app to replace it, or update it in ABOUT.', 'Abre la app para sustituirlo, o actual~237~zalo en ACERCA DE.'),
  ('The fail-closed guard', 'La protecci~243~n de fallo cerrado'),
  ('The boot script', 'El script de arranque'),
  ("This watchdog's last run", 'La ~250~ltima ejecuci~243~n de este vigilante'),
  (' reported a script error: ', ' inform~243~ de un error de script: '),
];

/// The script's Spanish words for a failure, as a shell function: `ev_es "text"`. The longest phrase goes first, so a short one
/// never splits a longer.
String get kSpanishEventFunction {
  final phrases = [...kSpanishEventPhrases]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  final swaps = phrases.map((p) {
    final from = p.$1.replaceAllMapped(RegExp(r'[\\.*\[\]^$|]'), (m) => '\\${m[0]}');
    final to = p.$2.replaceAllMapped(RegExp(r'[\\&|]'), (m) => '\\${m[0]}');
    return "-e '${'s|$from|$to|g'.replaceAll("'", r"'\''")}'";
  });
  return 'ev_es() {\n  printf \'%s\\n\' "\$1" | sed ${swaps.join(' \\\n    ')}\n}\n';
}

/// The subject's Spanish status word, as a shell function.
String get kSpanishStatusFunction {
  final arms = kSpanishSubjectWords.entries.where((e) => !e.key.contains(' ')).map((e) => '    ${e.key}) echo "${e.value}" ;;');
  return 'st_es() {\n  case "\$1" in\n${arms.join('\n')}\n    *) echo "\$1" ;;\n  esac\n}\n';
}

String _swap(String text, List<(String, String)> pairs) => pairs.fold(text, (t, p) => t.replaceAll(p.$1, p.$2));

/// [english], a built watchdog script, with its emails in Spanish.
String spanishWatchdogScript(String english) {
  // Fault, script and firmware text before the page's: the page's shorter pieces are inside some of them.
  var s = _swap(english, [
    ...kSpanishFaultPairs,
    ...kSpanishScriptPairs,
    ...kSpanishFirmwarePairs,
    ...kSpanishHeadlinePairs,
    ...kSpanishPagePairs,
  ]).replaceAll('__UTF8_SED__', kUtf8SedCommand);
  // The subject: the status word, and the default words only while they are still the default.
  s = s.replaceAll(r' $STATUS - $IFACE:$DESC"', r' $(st_es "$STATUS") - $IFACE:$DESC"');
  s = s.replaceAllMapped(
    RegExp(r'^( *)EMAIL_SUBJECT="\$\(nvram get \$\{K\}wd_email_subject\)"$', multiLine: true),
    (m) => '${m[0]}\n${m[1]}[ "\$EMAIL_SUBJECT" != "$kEnglishDefaultSubject" ] || EMAIL_SUBJECT="$kSpanishDefaultSubject"',
  );
  // Accented letters, just before either mailer reads the message.
  s = s.replaceAllMapped(
    RegExp(r'^( *)(?:/jffs/cfg-pia-wg/mailsend-go -ssl|/usr/sbin/sendmail \\)', multiLine: true),
    (m) => '${m[1]}$kEntitySedCommand\n${m[0]}',
  );
  return s.replaceFirst('fault_mail() {', '$kSpanishStatusFunction$kSpanishEventFunction\nfault_mail() {');
}

/// [english], a built email page, in Spanish. The test email is made by the app, so it carries its entities already.
String spanishEmailPage(String english) =>
    emailAccentEntities(_swap(english, [kSpanishTestHeadline, ...kSpanishTestPairs, ...kSpanishPagePairs]));
