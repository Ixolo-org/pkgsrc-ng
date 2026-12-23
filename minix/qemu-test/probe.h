#include <QObject>
class Probe : public QObject {
	Q_OBJECT
	Q_PROPERTY(int value READ value WRITE setValue NOTIFY valueChanged)
public:
	int value() const { return v; }
	void setValue(int x) { v = x; emit valueChanged(x); }
signals:
	void valueChanged(int);
public slots:
	void reset() { setValue(0); }
private:
	int v = 0;
};
