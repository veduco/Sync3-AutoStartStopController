.pragma library

var activeOwner = null;

function claim(instance) {
    if (activeOwner === null || activeOwner === instance) {
        activeOwner = instance;
        return true;
    }
    return false;
}

function release(instance) {
    if (activeOwner === instance) {
        activeOwner = null;
    }
}
