import QtQuick

Item {
    id: root
    property string condition: ""
    implicitWidth: 24
    implicitHeight: 24

    readonly property string iconKey: {
        const c = String(condition || "").toLowerCase();
        if (/thunder|storm/.test(c)) return "storm";
        if (/snow|sleet|blizzard|ice/.test(c)) return "snow";
        if (/rain|drizzle|shower/.test(c)) return "rain";
        if (/fog|mist|haze/.test(c)) return "fog";
        if (/overcast/.test(c)) return "cloudy";
        if (/partly|few cloud/.test(c)) return "partly-cloudy";
        if (/cloud/.test(c)) return "cloudy";
        if (/sun|clear/.test(c)) return "sun";
        return "partly-cloudy";
    }

    Image {
        anchors.fill: parent
        source: Qt.resolvedUrl("icons/weather/" + root.iconKey + ".svg")
        sourceSize.width: Math.max(32, Math.ceil(root.width * 2))
        sourceSize.height: Math.max(32, Math.ceil(root.height * 2))
        smooth: true
        mipmap: true
    }
}
