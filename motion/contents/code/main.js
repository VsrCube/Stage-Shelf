/*
    This file is part of the KDE project.

    SPDX-FileCopyrightText: 2018 Vlad Zahorodnii <vlad.zahorodnii@kde.org>

    SPDX-License-Identifier: GPL-2.0-or-later
*/

"use strict";

var squashEffect = {
    duration: animationTime(250),
    loadConfig: function () {
        squashEffect.duration = animationTime(250);
    },
    iconGeometry: function (window) {
        var iconRect = window.iconGeometry;
        if (iconRect.width != 0 && iconRect.height != 0) {
            return iconRect;
        }

        var windowRect = window.geometry;
        return {
            x: windowRect.x + windowRect.width / 2,
            y: windowRect.y + windowRect.height / 2,
            width: 0,
            height: 0
        };
    },
    slotWindowMinimized: function (window) {
        if (effects.hasActiveFullScreenEffect) {
            return;
        }

        window.setData(Effect.WindowForceBlurRole, true);

        var iconRect = squashEffect.iconGeometry(window);

        if (window.unminimizeAnimation) {
            if (redirect(window.unminimizeAnimation, Effect.Backward)) {
                return;
            }
            cancel(window.unminimizeAnimation);
            delete window.unminimizeAnimation;
        }

        if (window.minimizeAnimation) {
            if (redirect(window.minimizeAnimation, Effect.Forward)) {
                return;
            }
            cancel(window.minimizeAnimation);
        }

        var windowRect = window.geometry;

        window.setData(Effect.WindowForceBlurRole, true);

        window.minimizeAnimation = animate({
            window: window,
            curve: QEasingCurve.InCubic,
            duration: squashEffect.duration,
            keepAlive: false,
            animations: [
                {
                    type: Effect.Size,
                    from: {
                        value1: windowRect.width,
                        value2: windowRect.height
                    },
                    to: {
                        value1: iconRect.width,
                        value2: iconRect.height
                    }
                },
                {
                    type: Effect.Translation,
                    from: {
                        value1: 0.0,
                        value2: 0.0
                    },
                    to: {
                        value1: iconRect.x - windowRect.x -
                            (windowRect.width - iconRect.width) / 2,
                        value2: iconRect.y - windowRect.y -
                            (windowRect.height - iconRect.height) / 2,
                    }
                },
                {
                    type: Effect.Opacity,
                    from: 1.0,
                    to: 0.0
                }
            ]
        });
    },
    slotWindowUnminimized: function (window) {
        if (effects.hasActiveFullScreenEffect) {
            return;
        }

        window.setData(Effect.WindowForceBlurRole, true);

        var iconRect = squashEffect.iconGeometry(window);

        if (window.minimizeAnimation) {
            if (redirect(window.minimizeAnimation, Effect.Backward)) {
                return;
            }
            cancel(window.minimizeAnimation);
            delete window.minimizeAnimation;
        }

        if (window.unminimizeAnimation) {
            if (redirect(window.unminimizeAnimation, Effect.Forward)) {
                return;
            }
            cancel(window.unminimizeAnimation);
        }

        var windowRect = window.geometry;

        window.setData(Effect.WindowForceBlurRole, true);

        window.unminimizeAnimation = animate({
            window: window,
            curve: QEasingCurve.OutCubic,
            duration: squashEffect.duration,
            keepAlive: false,
            animations: [
                {
                    type: Effect.Size,
                    from: {
                        value1: iconRect.width,
                        value2: iconRect.height
                    },
                    to: {
                        value1: windowRect.width,
                        value2: windowRect.height
                    }
                },
                {
                    type: Effect.Translation,
                    from: {
                        value1: iconRect.x - windowRect.x -
                            (windowRect.width - iconRect.width) / 2,
                        value2: iconRect.y - windowRect.y -
                            (windowRect.height - iconRect.height) / 2,
                    },
                    to: {
                        value1: 0.0,
                        value2: 0.0
                    }
                },
                {
                    type: Effect.Opacity,
                    from: 0.0,
                    to: 1.0
                }
            ]
        });
    },
    slotWindowAdded: function (window) {
        window.minimizedChanged.connect(() => {
            try {
                if (fly(window)) return;
            } catch (err) {
                console.warn("Stage Shelf transition unavailable", String(err));
            }
            if (window.minimized) {
                squashEffect.slotWindowMinimized(window);
            } else {
                squashEffect.slotWindowUnminimized(window);
            }
        });
    },
    restoreForceBlurState: function(window) {
        window.setData(Effect.WindowForceBlurRole, null);
    },
    init: function () {
        effect.configChanged.connect(squashEffect.loadConfig);
        effect.animationEnded.connect(this.restoreForceBlurState.bind(this));

        effects.windowAdded.connect(squashEffect.slotWindowAdded);
        for (const window of effects.stackingOrder) {
            squashEffect.slotWindowAdded(window);
        }
    }
};

// SPDX-License-Identifier: GPL-2.0-or-later
// Stage Shelf requests are synchronous, confined to the KWin-owned QWindow.
// The script alone requests minimize animations. A drag hint below also
// lets the script spring open a card during an external Wayland drag.
var stageWindow = null;
// Hide only the compositor paint pass during an interactive move. Changing
// Window.opacity also blanks KWin's thumbnail of the same client.
var maskedPaint=null;
function syncMask() {
    if(maskedPaint) { cancel(maskedPaint); maskedPaint=null; }
    const client=stageWindow && stageWindow.masked;
    if(!client) return;
    const w=effects.stackingOrder.find(o=>o.normalWindow && !o.internalWindow &&
        o.move && o.pid===client.pid);
    if(!w) return;
    maskedPaint=set({window:w,duration:16,keepAlive:false,
        animations:[{type:Effect.Opacity,from:1,to:0}]});
    stageWindow.maskReady=true;
}
function findShelf(w) {
    const handle = w.internalWindow;
    if (!handle || !["StageShelf","StageShelfReturn"].includes(handle.objectName)) return;
    // These are compositor-owned preview surfaces. Normal apps keep their
    // own open and close effects, even when they belong to a shelf group.
    effect.grab(w, Effect.WindowAddedGrabRole, true);
    effect.grab(w, Effect.WindowClosedGrabRole, true);
    const owner=handle.objectName === "StageShelf" ? handle : handle.ownerShelf;
    if(owner && stageWindow!==owner) {
        stageWindow=owner;
        owner.maskedChanged.connect(syncMask);
        if (carry && carry.armed) sendCarry(true);
        syncMask();
    }
}
// KWin internal QWindows don't receive Wayland data offers. Observe only
// a primary-button gesture originating inside an ordinary client, followed
// by travel and a drag cursor transition. Never take the grab or data offer.
var carry = null;
function sendCarry(value) {
    const s=stageWindow;
    if (s && typeof s.externalCarry==="function") s.externalCarry(value);
}
function endCarry() {
    if (carry && carry.armed) sendCarry(false);
    carry=null;
}
function armCarry() {
    if (!carry || carry.armed || !carry.moved || !carry.shape) return;
    if (!carry.from || effects.hasActiveFullScreenEffect || carry.from.move || carry.from.resize) {
        endCarry();
        return;
    }
    carry.armed=true;
    sendCarry(true);
}
effects.mouseChanged.connect(function(pos, old, buttons, previous) {
    if (!(buttons & 1)) {
        if (carry) endCarry();
        return;
    }
    if (!(previous & 1)) {
        endCarry();
        const w=effects.activeWindow;
        if (!w || !w.normalWindow || w.internalWindow || effects.hasActiveFullScreenEffect) return;
        const r=w.geometry, s=stageWindow;
        if (pos.x<r.x || pos.x>=r.x+r.width || pos.y<r.y || pos.y>=r.y+r.height) return;
        if (s && s.visible && pos.x>=s.x && pos.x<s.x+s.width && pos.y>=s.y && pos.y<s.y+s.height) return;
        carry={x:pos.x,y:pos.y,from:w,shape:false,moved:false,armed:false};
    }
    if (!carry) return;
    if (!carry.from || carry.from.move || carry.from.resize || effects.hasActiveFullScreenEffect) {
        endCarry();
        return;
    }
    if (!carry.moved && Math.abs(pos.x-carry.x)+Math.abs(pos.y-carry.y)>=12) {
        carry.moved=true;
        armCarry();
    }
});
effects.cursorShapeChanged.connect(function() {
    if (!carry || carry.armed) return;
    // The source may change the cursor before our travel threshold.
    const p=effects.cursorPos;
    if (Math.abs(p.x-carry.x)+Math.abs(p.y-carry.y)<4) return;
    carry.shape=true;
    armCarry();
});
effects.windowClosed.connect(function(w) { if (carry && carry.from===w) endCarry(); });
effects.windowAdded.connect(findShelf);
effects.stackingOrder.forEach(findShelf);

// WaveTask publishes global logical coordinates per window. Read them again
// on restore since the panel can move or reorder while a client is hidden.
function dockEndpoint(w, shelf) {
    if (!w.normalWindow || w.internalWindow) return null;
    const leaving = w.minimized;
    // Before the first card is mapped (e.g. only one window at login),
    // there may be no StageShelf QWindow yet. Meta+S sets skipSwitcher
    // synchronously before the minimize. Require a real dock slot as well.
    const requested = shelf ? shelf.dockHiding :
        w.skipSwitcher && !w.specialWindow && !w.keepAbove && !w.onAllDesktops;
    if (leaving ? !requested : !w.stageDockSlot) return null;
    const r = w.iconGeometry;
    const slot = r && r.width>0 && r.height>0 ?
        {x:r.x, y:r.y, width:r.width, height:r.height} :
        (leaving ? null : w.stageDockSlot);
    w.stageDockSlot = leaving ? slot : null;
    if (!slot) return null;
    // Converge inside the icon without squashing a widescreen window square.
    const f = w.geometry;
    const scale = Math.min(1, .48*slot.width/f.width, .48*slot.height/f.height);
    const width = f.width*scale, height = f.height*scale;
    return {x:slot.x+(slot.width-width)/2, y:slot.y+(slot.height-height)/2,
            width:width, height:height};
}

function fly(w) {
    const shelf = stageWindow;
    const dock = dockEndpoint(w, shelf);
    // A desktop switch is already animated by KWin. Suppress both the
    // shelf flight and Squash for synchronous initial grouping only.
    if(!dock && shelf && shelf.inFlight && shelf.switchingDesktop && w.normalWindow) {
        if(w.stageMotion) cancel(w.stageMotion);
        w.stageEnd=0;
        return true;
    }
    if (!dock && shelf && !shelf.inFlight && w.minimized && w.normalWindow &&
        !effects.hasActiveFullScreenEffect && !w.internalWindow &&
        typeof shelf.nativeMinimize==="function" &&
        shelf.nativeMinimize(w.pid,w.geometry.x,w.geometry.y)) {
        if(w.stageMotion) cancel(w.stageMotion);
        w.stageEnd=0;
        return true;
    }
    if ((!dock && (!shelf || !shelf.inFlight)) || effects.hasActiveFullScreenEffect ||
            effects.animationTimeFactor === 0 || !w.normalWindow) {
        if (w.stageMotion) {
            cancel(w.stageMotion);
            delete w.stageMotion;
        }
        return false;
    }
    const target = dock || shelf.flightRect;
    const rect = w.geometry;
    if (!target || target.width <= 0 || target.height <= 0 || !rect.width || !rect.height) return false;

    // Reverse a second click in place while the previous animation is running.
    if (w.stageMotion) {
        if (w.stageDockMotion===!!dock && (dock || !shelf.requestReturn) && Date.now()<w.stageEnd) {
            const forward = w.minimized===w.stageLeaving;
            if (redirect(w.stageMotion, forward ? Effect.Forward : Effect.Backward)) {
                const now=Date.now();
                w.stageEnd=now+Math.max(0,w.stageDuration-(w.stageEnd-now));
                return true;
            }
        }
        cancel(w.stageMotion);
    }
    if (w.minimizeAnimation) {
        cancel(w.minimizeAnimation);
        delete w.minimizeAnimation;
    }
    if (w.unminimizeAnimation) {
        cancel(w.unminimizeAnimation);
        delete w.unminimizeAnimation;
    }
    // The shelf can render a live, tilted thumbnail above its clipped list.
    // Acknowledge only this synchronous request so a missing or disabled
    // effect never leaves a second animation running on top of a real window.
    if (!dock && w.minimized && shelf.requestReturn) {
        // Keep the source painted through the first compositor frames even
        // when a fast drop gave the thumbnail no time to warm up.
        w.stageEnd = 0;
        if (shelf.approach>0) {
            shelf.returnAccepted = true;
            return true;
        }
        w.stageMotion = animate({
            window:w, keepAlive:false, duration:54, curve:QEasingCurve.InQuad,
            animations:[{type:Effect.Opacity,from:1,to:0}]
        });
        shelf.returnAccepted = true;
        return true;
    }
    const leaving = w.minimized;
    const size = {value1:rect.width, value2:rect.height};
    const small = {value1:target.width, value2:target.height};
    const offset = {value1:target.x-rect.x+(target.width-rect.width)/2,
                    value2:target.y-rect.y+(target.height-rect.height)/2};
    const zero = {value1:0, value2:0};
    const angle = dock ? 0 : shelf.flightTilt;
    const list = [
        {type:Effect.Size, from:leaving?size:small, to:leaving?small:size},
        {type:Effect.Translation, from:leaving?zero:offset, to:leaving?offset:zero}
    ];
    // Dissolve only near the icon, with the exact inverse on restore.
    if (dock) list.push({type:Effect.Opacity, from:leaving?1:0, to:leaving?0:1,
                         curve:leaving ? QEasingCurve.InExpo : QEasingCurve.OutExpo});
    // Keep the real surface parallel to the display. Only the small preview
    // tilts. A perspective rotation also rotates the translation in KWin.
    // Keep the incoming surface opaque so desktop icons cannot bleed through.
    // Keep timing local. Respect disabled motion without applying the global
    // acceleration to these already short, simultaneous transitions.
    w.stageLeaving = leaving;
    // The QML landing and the native window used to reach the midpoint
    // on different frames. Match the strip in both directions.
    const duration = dock || angle ? ((shelf && shelf.slideDuration) || 385) : 210;
    w.stageDockMotion = !!dock;
    w.stageDuration = duration;
    w.stageEnd = Date.now()+duration;
    w.stageMotion = animate({
        window:w, keepAlive:false,
        duration:duration,
        curve:dock || angle ? QEasingCurve.InOutSine : QEasingCurve.InOutCubic,
        animations:list
    });
    return true;
}

squashEffect.init();
