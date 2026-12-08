<cfscript>
/**
 * friendlyDate
 *
 * Returns the absolute difference between a date and now, in the largest
 * calendar unit that is at least 1. Past and future dates get the same text,
 * with no "ago" or "from now".
 *
 * Examples: "2 days", "1 hour", "less than 1 second".
 *
 * @dateThen The date to compare with now.
 */
string function friendlyDate( required date dateThen ) {
    var rightNow = now();
    var units    = [
        { "part": "yyyy", "name": "year" },
        { "part": "m",    "name": "month" },
        { "part": "d",    "name": "day" },
        { "part": "h",    "name": "hour" },
        { "part": "n",    "name": "minute" },
        { "part": "s",    "name": "second" }
    ];

    for ( var unit in units ) {
        var amount = abs( dateDiff( unit.part, arguments.dateThen, rightNow ) );
        if ( amount >= 1 ) {
            return amount & " " & unit.name & ( amount == 1 ? "" : "s" );
        }
    }

    return "less than 1 second";
}
</cfscript>
