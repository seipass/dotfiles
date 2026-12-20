pragma Singleton
import QtQuick
import "Theme.js" as Theme

QtObject {
    property var color: Theme.color

    // Keep Windows 11 Dark Fluent surfaces while allowing optional accent override
    function apply(json): bool {
        try {
            const generated = JSON.parse(json);
            const next = Object.assign({}, Theme.color);
            if (typeof generated.primary === "string" && /^#[0-9a-fA-F]{6}$/.test(generated.primary)) {
                next.primary = Theme.color.primary;
            }
            if (JSON.stringify(next) !== JSON.stringify(color)) color = next;
            return true;
        } catch (error) {
            return false;
        }
    }
}
