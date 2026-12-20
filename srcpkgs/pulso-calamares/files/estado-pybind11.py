#!/usr/bin/env python3
"""Calamares con pybind11: el texto de la barra sigue a pretty_status_message().

Con Boost.Python, Calamares le pregunta al módulo su pretty_status_message()
cada vez que el módulo informa avance (setprogress). Con pybind11, que es
lo que usa Pulso, ese paso quedó como "TODO: update prettyname" y el texto
se queda en pretty_name() durante todo el trabajo: la barra avanza, pero
no dice qué está haciendo (fase 0, F0-5). Esto hace lo mismo que el código
de Boost.Python, con el mismo candado (QMutex), porque el texto se lee
desde otro hilo.

Si el archivo no trae exactamente lo esperado (una versión nueva que ya
lo corrigió o cambió el código), no toca nada y lo dice: la compilación
sigue igual.

Uso: python3 estado-pybind11.py src/libcalamares/pybind11/PythonJob.cpp
"""
import sys

ANTES_EMIT = """    // TODO: update prettyname
    emit progress( progressValue );"""

DESPUES_EMIT = """    // Pulso Linux: like the Boost.Python backend, ask the module for its
    // pretty_status_message(). Only called from setprogress(), on the job
    // thread, inside the interpreter.
    try
    {
        auto scope = py::module_::import( "__main__" ).attr( "__dict__" );
        static constexpr char key_status[] = "pretty_status_message";
        if ( scope.contains( key_status ) )
        {
            const py::object func = scope[ key_status ];
            const auto s = QString::fromUtf8( func().cast< std::string >().c_str() ).trimmed();
            if ( !s.isEmpty() )
            {
                QMutexLocker lock( &m_d->descriptionMutex );
                m_d->description = s;
            }
        }
    }
    catch ( const py::error_already_set& e )
    {
        cWarning() << "Error in pretty_status_message():" << e.what();
    }
    catch ( const py::cast_error& e )
    {
        cWarning() << "pretty_status_message() did not return a string:" << e.what();
    }
    emit progress( progressValue );"""

ANTES_ESTADO = """    // The description is updated when progress is reported, see emitProgress()
    if ( m_d->description.isEmpty() )
    {
        return tr( "Running %1 operation." ).arg( prettyName() );
    }
    else
    {
        return m_d->description;
    }"""

DESPUES_ESTADO = """    // The description is updated when progress is reported, see emitProgress()
    QString description;
    {
        QMutexLocker lock( &m_d->descriptionMutex );
        description = m_d->description;
    }
    if ( description.isEmpty() )
    {
        return tr( "Running %1 operation." ).arg( prettyName() );
    }
    else
    {
        return description;
    }"""

CAMBIOS = [
    ("#include <QDir>\n", "#include <QDir>\n#include <QMutex>\n#include <QMutexLocker>\n"),
    ("    QString description;  // Obtained from the Python code\n",
     "    QString description;  // Obtained from the Python code\n"
     "    mutable QMutex descriptionMutex;  // Pulso Linux: read from other threads\n"),
    (ANTES_ESTADO, DESPUES_ESTADO),
    ("    m_d->description = getPrettyNameFromScope( scope );\n",
     "    {\n"
     "        const QString description = getPrettyNameFromScope( scope );\n"
     "        QMutexLocker lock( &m_d->descriptionMutex );\n"
     "        m_d->description = description;\n"
     "    }\n"),
    (ANTES_EMIT, DESPUES_EMIT),
]


def main():
    ruta = sys.argv[1]
    with open(ruta, encoding="utf-8") as f:
        texto = f.read()
    faltan = [i + 1 for i, (viejo, _) in enumerate(CAMBIOS) if texto.count(viejo) != 1]
    if faltan:
        print("estado-pybind11: el código no es el esperado (partes {}); no se cambia nada".format(faltan))
        return 0
    for viejo, nuevo in CAMBIOS:
        texto = texto.replace(viejo, nuevo)
    with open(ruta, "w", encoding="utf-8") as f:
        f.write(texto)
    print("estado-pybind11: aplicado (el texto de la barra sigue a pretty_status_message)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
