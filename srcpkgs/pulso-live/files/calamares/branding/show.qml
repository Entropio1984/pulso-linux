/* Lo que se ve mientras se instala. Los textos van en inglés, como los de
 * Calamares, y se traducen en ../idiomas/*.po. */
import QtQuick
import calamares.slideshow 1.0

Presentation {
	id: presentacion

	Timer {
		interval: 15000
		running: presentacion.activatedInCalamares
		repeat: true
		onTriggered: presentacion.goToNextSlide()
	}

	Rectangle {
		anchors.fill: parent
		color: "#151e3e"
		z: -1
	}

	component Lamina: Slide {
		id: lamina
		property string titulo
		property string texto

		Column {
			anchors.centerIn: parent
			width: Math.min(parent.width * 0.85, 620)
			spacing: 20

			Image {
				source: "file:///usr/share/icons/hicolor/256x256/places/start-here-pulso.png"
				fillMode: Image.PreserveAspectFit
				width: Math.min(lamina.height * 0.35, 160)
				height: width
				anchors.horizontalCenter: parent.horizontalCenter
			}
			Text {
				text: lamina.titulo
				width: parent.width
				horizontalAlignment: Text.AlignHCenter
				wrapMode: Text.WordWrap
				font { family: "Inter"; pixelSize: 26; bold: true }
				color: "#ffffff"
			}
			Text {
				text: lamina.texto
				width: parent.width
				horizontalAlignment: Text.AlignHCenter
				wrapMode: Text.WordWrap
				lineHeight: 1.2
				font { family: "Inter"; pixelSize: 17 }
				color: "#c3cbe6"
			}
		}
	}

	Lamina {
		titulo: qsTr("Performance for everyone")
		texto: qsTr("Pulso Linux takes care of the memory and the disk of your computer, so that it responds quickly even if it is not new.")
	}
	Lamina {
		titulo: qsTr("Ready to use")
		texto: qsTr("Browse the web, open PDF documents and watch videos: all of that is already installed.")
	}
	Lamina {
		titulo: qsTr("If the screen does not look right")
		texto: qsTr("When you turn on the computer, choose the safe graphics mode in the menu. It works with almost any graphics card.")
	}
	Lamina {
		titulo: qsTr("When it finishes")
		texto: qsTr("When the computer restarts, remove the USB drive so that it starts from the disk.")
	}

	function onActivate() { presentacion.currentSlide = 0 }
	function onLeave() { }
}
