// qt6probe2: on-target checks for the Qt modules built on top of qtbase.
// Usage: qt6probe2 svg|formats|qml|quick [seconds]
// "quick" opens a Qt Quick window (software scene graph) on the compositor.
#include <QtCore>
#include <QtGui>
#include <QtSvg>
#include <QtQml>
#include <QtQuick>
#include <cstdio>

static int failures = 0;

static void check(const char *name, bool ok, const QString &detail = QString())
{
	std::printf("CHECK %-22s %s %s\n", name, ok ? "PASS" : "FAIL", qPrintable(detail));
	std::fflush(stdout);
	if (!ok)
		failures++;
}

static const char svg[] =
    "<svg xmlns='http://www.w3.org/2000/svg' width='200' height='100'>"
    "<rect width='200' height='100' fill='#204080'/>"
    "<circle cx='50' cy='50' r='40' fill='orange'/>"
    "<text x='100' y='60' fill='white' font-size='24'>SVG</text></svg>";

static void svgTest()
{
	QSvgRenderer r{QByteArray(svg)};
	check("svg-valid", r.isValid(), QStringLiteral("%1x%2").arg(r.defaultSize().width()).arg(r.defaultSize().height()));
	QImage img(200, 100, QImage::Format_ARGB32);
	img.fill(Qt::transparent);
	QPainter p(&img);
	r.render(&p);
	p.end();
	QColor c = img.pixelColor(50, 50);
	check("svg-render", c.red() > 200 && c.green() > 100 && c.blue() < 80, c.name());
	QImage viaPlugin;
	check("svg-imageplugin", viaPlugin.loadFromData(QByteArray(svg), "svg"), QStringLiteral("QImage svg plugin"));
}

static void formats()
{
	QStringList f;
	for (const QByteArray &b : QImageReader::supportedImageFormats())
		f << QString::fromLatin1(b);
	check("image-formats", f.contains(QStringLiteral("svg")) && f.contains(QStringLiteral("webp")) && f.contains(QStringLiteral("tiff")),
	    f.join(QLatin1Char(',')));
	QImage img(64, 64, QImage::Format_RGB32);
	img.fill(QColor(10, 200, 30));
	for (const char *fmt : {"webp", "tiff"}) {
		QByteArray buf;
		QBuffer b(&buf);
		b.open(QIODevice::WriteOnly);
		bool w = img.save(&b, fmt);
		QImage back;
		bool r = back.loadFromData(buf, fmt);
		check(fmt[0] == 'w' ? "webp-roundtrip" : "tiff-roundtrip", w && r && back.size() == img.size(),
		    QString::number(buf.size()) + QStringLiteral(" bytes"));
	}
}

static void qml()
{
	QJSEngine js;
	QJSValue v = js.evaluate(QStringLiteral("[1,2,3].map(x => x * 14).reduce((a, b) => a + b) + Math.max(0, 0)"));
	check("js-eval", v.toInt() == 84, v.toString());
	QJSValue d = js.evaluate(QStringLiteral("new Date(Date.UTC(2026, 11, 21)).toISOString()"));
	check("js-date", d.toString().startsWith(QStringLiteral("2026-12-21")), d.toString());
	QQmlEngine e;
	QQmlComponent c(&e);
	c.setData("import QtQml\nQtObject { property int answer: 6 * 7; property string s: Qt.platform.os }", QUrl());
	std::unique_ptr<QObject> o(c.create());
	check("qml-component", o && o->property("answer").toInt() == 42,
	    o ? QStringLiteral("answer=%1 os=%2").arg(o->property("answer").toInt()).arg(o->property("s").toString()) : c.errorString());
}

static int quick(int secs)
{
	check("platform", true, QGuiApplication::platformName());
	check("sg-backend", true, QQuickWindow::sceneGraphBackend());
	QQuickView view;
	view.setTitle(QStringLiteral("qt6probe2 (Qt Quick)"));
	view.setResizeMode(QQuickView::SizeRootObjectToView);
	QByteArray src =
	    "import QtQuick\n"
	    "Rectangle { width: 480; height: 300; color: '#203040'\n"
	    "  property int frames: 0\n"
	    "  Text { anchors.horizontalCenter: parent.horizontalCenter; y: 20; color: 'white';"
	    "         font.pixelSize: 24; text: 'Qt Quick on Ixolo' }\n"
	    "  Rectangle { id: box; width: 80; height: 80; radius: 16; y: 120; color: 'orange'\n"
	    "    NumberAnimation on x { from: 20; to: 380; duration: 2000; loops: Animation.Infinite }\n"
	    "    RotationAnimation on rotation { from: 0; to: 360; duration: 3000; loops: Animation.Infinite } }\n"
	    "  Text { x: 10; y: 270; color: '#a0c0ff'; text: 'frames ' + frames }\n"
	    "  Timer { interval: 100; running: true; repeat: true; onTriggered: parent.frames++ }\n"
	    "}\n";
	QTemporaryFile f(QDir::tempPath() + QStringLiteral("/probeXXXXXX.qml"));
	f.open();
	f.write(src);
	f.flush();
	view.setSource(QUrl::fromLocalFile(f.fileName()));
	check("quick-load", view.status() == QQuickView::Ready,
	    view.errors().isEmpty() ? QString() : view.errors().first().toString());
	int swapped = 0;
	QObject::connect(&view, &QQuickWindow::frameSwapped, [&] { swapped++; });
	view.show();
	bool exposed = false;
	QTimer::singleShot(secs * 1000, qApp, [&] {
		exposed = view.isExposed();
		QCoreApplication::quit();
	});
	QGuiApplication::exec();
	check("quick-frames", swapped >= 10, QString::number(swapped) + QStringLiteral(" frames"));
	check("quick-exposed", exposed);
	return 0;
}

int main(int argc, char **argv)
{
	QString mode = argc > 1 ? QString::fromLocal8Bit(argv[1]) : QStringLiteral("svg");
	QGuiApplication app(argc, argv);
	if (mode == QLatin1String("svg")) svgTest();
	else if (mode == QLatin1String("formats")) formats();
	else if (mode == QLatin1String("qml")) qml();
	else quick(argc > 2 ? atoi(argv[2]) : 15);
	std::printf("QT6PROBE2 %s %s failures=%d\n", qPrintable(mode), failures ? "FAILED" : "OK", failures);
	return failures;
}
