// The place card on the screen (see place_card.dart): a small map with the
// way there, what is known about the place, and buttons.
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'link.dart';
import 'look.dart';
import 'maps_app.dart';
import 'phone_place.dart';
import 'place_card.dart';
import 'place_trip.dart';
import 'small_map.dart';

class PlaceCardView extends StatefulWidget {
  const PlaceCardView(this.api, this.card, {super.key, this.onOpened});
  final Api api;
  final PlaceCard card;

  /// Called after another app opened (the panel closes itself with it).
  final VoidCallback? onOpened;

  @override
  State<PlaceCardView> createState() => _PlaceCardViewState();
}

class _PlaceCardViewState extends State<PlaceCardView> {
  PlaceTrip? _trip;

  /// Why there is no trip, for the person.
  String _trouble = '';
  bool _isLooking = false;

  /// The person has to say yes to Android's question first.
  bool _needsYes = false;

  @override
  void initState() {
    super.initState();
    _findTrip(mayAsk: false);
  }

  /// Android's question comes only after a tap. Otherwise an old chat could
  /// ask for the location the moment it opens.
  Future<void> _findTrip({required bool mayAsk}) async {
    setState(() {
      _isLooking = true;
      _needsYes = false;
      _trouble = '';
    });
    PlaceTrip? trip;
    var trouble = '';
    var needsYes = false;
    try {
      final here = await findPhone(mayAsk: mayAsk);
      trip = await widget.api.placeTrip(here, widget.card.point);
    } on PhonePlaceError catch (error) {
      needsYes = error.why == NoPlace.notAsked;
      trouble = _whyNoPlace(error.why);
    } catch (_) {
      trouble = 'No travel time right now.';
    }
    if (!mounted) return;
    setState(() {
      _trip = trip;
      _trouble = trouble;
      _needsYes = needsYes;
      _isLooking = false;
    });
  }

  String _whyNoPlace(NoPlace why) => switch (why) {
    NoPlace.notAsked => '',
    NoPlace.refused =>
      'For the travel time, allow location for Kevin in Android\'s settings.',
    NoPlace.off => 'For the travel time, turn on location on this phone.',
    NoPlace.unknown => 'This phone does not know where it is right now.',
  };

  /// Does what a button says, and tells the person when it did not work.
  Future<void> _open(Future<String?> Function(PlaceCard) open) async {
    final problem = await open(widget.card);
    if (problem == null) {
      widget.onOpened?.call();
    } else if (mounted) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(problem)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: k.bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: k.edge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _map(),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ..._facts(context),
                const SizedBox(height: 10),
                _buttons(context),
                const SizedBox(height: 8),
                // The free data asks for its sources to be named.
                Text(
                  'Map data © OpenStreetMap, Overture Maps',
                  style: TextStyle(color: k.soft, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _map() => Semantics(
    button: true,
    label: 'Map. Opens in a maps app.',
    child: GestureDetector(
      onTap: () => _open(openOnMap),
      child: SizedBox(
        height: 170,
        child: SmallMap(
          place: widget.card.point,
          way: _trip?.line ?? const [],
          loadTile: widget.api.mapTile,
        ),
      ),
    ),
  );

  List<Widget> _facts(BuildContext context) {
    final k = KevinColors.of(context);
    final card = widget.card;
    return [
      Text(
        card.name,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      if (card.category.isNotEmpty)
        Text(card.category, style: TextStyle(color: k.soft, fontSize: 13.5)),
      const SizedBox(height: 6),
      _travelTime(),
      if (card.address != card.name) _Fact(Icons.place, card.address),
      if (card.hours != null)
        _Fact(Icons.schedule, card.hours!.describe(context, DateTime.now())),
      if (card.atAddress.isNotEmpty)
        _Fact(Icons.store, 'Here: ${_names(card.atAddress)}'),
      if (card.nearby.isNotEmpty)
        _Fact(Icons.near_me, 'Nearby: ${_names(card.nearby)}'),
    ];
  }

  Widget _travelTime() {
    final trip = _trip;
    if (trip != null) {
      return _Fact(Icons.directions_car, '${trip.label} from here');
    }
    if (_isLooking) {
      return const _Fact(Icons.directions_car, 'Looking for the way…');
    }
    if (_needsYes) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SoftChip(
          'Travel time',
          icon: Icons.my_location,
          onTap: () => _findTrip(mayAsk: true),
        ),
      );
    }
    return _Fact(Icons.directions_car, _trouble);
  }

  String _names(List<OtherPlace> places) =>
      [for (final place in places) place.name].join(', ');

  Widget _buttons(BuildContext context) {
    final website = widget.card.website;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        SoftChip(
          'Directions',
          icon: Icons.directions,
          onTap: () => _open(startDirections),
        ),
        if (widget.card.phone.isNotEmpty)
          SoftChip('Call', icon: Icons.phone, onTap: () => _open(callPlace)),
        if (website != null)
          SoftChip(
            'Website',
            icon: Icons.language,
            onTap: () => openLink(context, website.toString()),
          ),
      ],
    );
  }
}

/// One line of the card, with a small icon in front.
class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.words);
  final IconData icon;
  final String words;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: k.soft),
          const SizedBox(width: 8),
          Expanded(child: Text(words)),
        ],
      ),
    );
  }
}
